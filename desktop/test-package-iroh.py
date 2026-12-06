"""Verify a packaged Windows server from a second Iroh endpoint using synthetic DSH data."""

import ctypes
import hashlib
import http.client
import json
import os
import queue
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path


def invitation(process):
    replies = queue.Queue()

    def read():
        for line in process.stdout:
            if line.startswith("{"):
                replies.put(json.loads(line))

    threading.Thread(target=read, daemon=True).start()
    deadline = time.monotonic() + 35
    awaiting_reply = False
    while time.monotonic() < deadline and process.poll() is None:
        # A second invitation invalidates the first, including one still in
        # stdout while Node is starting. Keep exactly one private request in flight.
        if not awaiting_reply:
            process.stdin.write("pair\n")
            process.stdin.flush()
            awaiting_reply = True
        try:
            reply = replies.get(timeout=0.7)
            if reply.get("v") == 2 and reply.get("iroh", {}).get("relayUrl"):
                return reply
            if reply.get("v") == 2 or reply.get("type") == "pairing_error":
                awaiting_reply = False
        except queue.Empty:
            pass
        time.sleep(0.2)
    raise RuntimeError("Packaged Iroh server did not register with a relay")


def signed_pairing(node, invite):
    script = """
        import { readFileSync } from 'node:fs';
        import { generateKeyPairSync, sign } from 'node:crypto';
        const { code, pin } = JSON.parse(readFileSync(0, 'utf8'));
        const { publicKey, privateKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
        const bytes = Buffer.from(JSON.stringify(['clovertap-pair-v2', pin, code]));
        console.log(JSON.stringify({ code,
          pairPublicKey: publicKey.export({ type: 'spki', format: 'der' }).toString('base64url'),
          pairSignature: sign('sha256', bytes, privateKey).toString('base64url') }));
    """
    result = subprocess.run([node, '--input-type=module', '-e', script],
                            input=json.dumps(invite), capture_output=True, text=True, check=True)
    return json.loads(result.stdout)


def request(port, pin, method, target, body=None, token=None):
    # This isolated service's certificate is authenticated by the pairing fingerprint.
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    conn = http.client.HTTPSConnection("127.0.0.1", port, timeout=15, context=context)
    try:
        conn.connect()
        if hashlib.sha256(conn.sock.getpeercert(True)).hexdigest() != pin:
            raise RuntimeError("Server certificate fingerprint mismatch")
        headers = {"Content-Type": "application/json"} if body is not None else {}
        if token:
            headers["Authorization"] = "Bearer " + token
        conn.request(method, target, json.dumps(body) if body is not None else None, headers)
        response = conn.getresponse()
        return response.status, json.loads(response.read())
    finally:
        conn.close()


def main(package, client):
    lib = ctypes.CDLL(str(client))
    lib.clover_iroh_open.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int32]
    lib.clover_iroh_open.restype = lib.clover_iroh_path.restype = ctypes.c_int32
    lib.clover_iroh_close.argtypes = lib.clover_iroh_path.argtypes = [ctypes.c_int32]
    lib.clover_iroh_close.restype = None
    node = package / "runtime/node.exe"
    with tempfile.TemporaryDirectory(prefix="clover-release-iroh-") as temp:
        root = Path(temp)
        state, data, project = (root / name for name in ("state", "dsh", "project"))
        for folder in (state, data, project):
            folder.mkdir()
        subprocess.run([node, Path(__file__).with_name("test-dsh-fixture.mjs"), data, project, "relay-sample"], check=True)
        (state / "tools.json").write_text(json.dumps({"version": 1, "tools": [
            {"id": "deepseek-harness", "enabled": True, "home": str(data)}
        ]}), encoding="utf8")
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            port = probe.getsockname()[1]
        env = {**os.environ, "AGENT_MONITOR_OPENSSL": str(package / "runtime/openssl/openssl.exe"),
               "OPENSSL_CONF": str(package / "runtime/openssl/openssl.cnf"), "DSH_HOME": str(data)}
        proc = subprocess.Popen([node, package / "server/main.ts", "--private-stdio", "--iroh", "--state-dir",
                                 state, "--project", project, "--codex-home", root / "codex", "--port", str(port)],
                                cwd=package, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, text=True, encoding="utf8", creationflags=subprocess.CREATE_NO_WINDOW)
        try:
            qr = invitation(proc)
            endpoint = qr["iroh"]
            token = None
            for force_relay in (False, True):
                tunnel = lib.clover_iroh_open(endpoint["endpointId"].encode(), endpoint["relayUrl"].encode(), force_relay)
                assert tunnel > 0, "Iroh endpoint connection failed"
                try:
                    assert request(tunnel, qr["pin"], "GET", "/v2/sessions")[0] == 401
                    if token is None:
                        status, result = request(tunnel, qr["pin"], "POST", "/v2/pair", signed_pairing(node, qr))
                        assert status == 200
                        token = result["token"]
                    status, result = request(tunnel, qr["pin"], "GET", "/v2/sessions", token=token)
                    assert status == 200 and [s["id"] for s in result["sessions"]] == ["relay-sample"]
                    session = result["sessions"][0]
                    path = "/v2/sessions/deepseek-harness/" + session["projectId"] + "/" + session["id"]
                    status, detail = request(tunnel, qr["pin"], "GET", path, token=token)
                    assert status == 200 and "DSH answer relay-sample" in json.dumps(detail)
                    wanted = 2 if force_relay else 1
                    deadline = time.monotonic() + 12
                    while time.monotonic() < deadline and lib.clover_iroh_path(tunnel) != wanted:
                        time.sleep(0.15)
                    assert lib.clover_iroh_path(tunnel) == wanted, "Unexpected Iroh transport selection"
                    print("Pinned HTTPS, 401 without token and paired DSH answer over " + ("official relay" if force_relay else "direct"))
                finally:
                    lib.clover_iroh_close(tunnel)
        finally:
            if proc.poll() is None:
                proc.stdin.write("quit\n")
                proc.stdin.close()
            try:
                proc.wait(6)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()


if __name__ == "__main__":
    main(*(Path(arg).resolve() for arg in sys.argv[1:]))
