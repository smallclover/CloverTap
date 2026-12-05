"""Build a self-contained Windows x64 release. Requires Python 3.11+ on the build PC."""
import argparse
import base64
import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import tarfile
import tempfile
import tomllib
import zipfile
from pathlib import Path, PurePosixPath
from urllib.request import urlopen


ROOT = Path(__file__).resolve().parents[1]
SERVER = ROOT / "server"
DIST = ROOT / "dist"
SERVICE_FILES = (
    "codex-log.ts", "identity.ts", "images.ts", "iroh.ts", "main.ts", "models.ts",
    "opencode.ts", "pair-window.ts", "pair-window.cs", "projects.ts", "turns.ts",
    "tool-sources.ts", "tool-discovery.ts", "deepseek-harness.ts",
    "codex-followup.ts", "followup-requests.ts", "remote-history.ts", "state-json.ts",
    "package.json", "package-lock.json", "README.md",
)


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def download(url):
    with urlopen(url, timeout=60) as response:
        return response.read()


def write_node(archive, node, metadata):
    version = subprocess.check_output([node, "--version"], text=True).strip()
    architecture = subprocess.check_output([node, "-p", "process.arch"], text=True).strip()
    if not re.fullmatch(r"v\d+\.\d+\.\d+", version) or int(version[1:].split(".")[0]) < 24 or architecture != "x64":
        raise ValueError("Windows x64 Node.js 24+ is required.")
    if metadata:
        license_text = (metadata / "Node-LICENSE.txt").read_bytes()
        manifest = (metadata / "Node-SHA256.txt").read_bytes()
    else:
        license_text = download(f"https://raw.githubusercontent.com/nodejs/node/{version}/LICENSE")
        manifest = download(f"https://nodejs.org/dist/{version}/SHASUMS256.txt")
    digest = sha256(node.read_bytes())
    if [digest, "win-x64/node.exe"] not in [line.split() for line in manifest.decode().splitlines()]:
        raise ValueError("node.exe does not match the official Windows x64 release.")
    if b"Node.js" not in license_text or b"Permission is hereby granted" not in license_text:
        raise ValueError("Expected the full Node distribution LICENSE.")
    archive.write(node, "runtime/node.exe")
    archive.writestr("notices/Node-LICENSE.txt", license_text)
    archive.writestr("notices/Node-version.txt", f"Node.js {version} win-x64/node.exe SHA256 {digest}\n")


def write_packages(archive, cache):
    packages = json.loads((SERVER / "package-lock.json").read_text(encoding="utf-8"))["packages"]
    for name, info in sorted(packages.items()):
        if not name or info.get("dev") or "win32" not in info.get("os", ["win32"]) or "x64" not in info.get("cpu", ["x64"]):
            continue
        if not name.startswith("node_modules/") or ".." in PurePosixPath(name).parts:
            raise ValueError(f"Invalid lockfile package path: {name}")
        algorithm, encoded = info["integrity"].split("-", 1)
        if algorithm != "sha512" or not info["resolved"].startswith("https://registry.npmjs.org/"):
            raise ValueError(f"Expected an integrity-pinned public npm tarball for {name}")
        digest = base64.b64decode(encoded, validate=True)
        key = digest.hex()
        cached = cache / "_cacache" / "content-v2" / algorithm / key[:2] / key[2:4] / key[4:]
        data = cached.read_bytes() if cached.is_file() else download(info["resolved"])
        if hashlib.sha512(data).digest() != digest:
            raise ValueError(f"Invalid npm package checksum: {name}")
        with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as package:
            for entry in package:
                path = PurePosixPath(entry.name)
                if path.is_absolute() or path.parts[0] != "package" or ".." in path.parts or "\\" in entry.name:
                    raise ValueError(f"Invalid path in {name}: {entry.name}")
                if entry.isdir():
                    continue
                if not entry.isfile():
                    raise ValueError(f"Invalid file in {name}: {entry.name}")
                archive.writestr("/".join(("server", name, *path.parts[1:])), package.extractfile(entry).read())


def write_rust_notices(archive):
    lock = ROOT / "transport" / "iroh" / "Cargo.lock"
    registries = list((Path(os.environ.get("CARGO_HOME", Path.home() / ".cargo")) / "registry" / "src").glob("*"))
    if not registries:
        raise ValueError("Run cargo fetch --locked for transport/iroh before packaging.")
    archive.write(lock, "notices/iroh-Cargo.lock")
    texts = set()
    index = []
    for crate in tomllib.loads(lock.read_text(encoding="utf-8"))["package"]:
        if not crate.get("source", "").startswith("registry+"):
            continue
        name, version = crate["name"], crate["version"]
        directory = next((p / f"{name}-{version}" for p in registries if (p / f"{name}-{version}" / "Cargo.toml").is_file()), None)
        if not directory:
            index.append(f"{name} {version} | https://crates.io/crates/{name}/{version}")
            continue
        meta = tomllib.loads((directory / "Cargo.toml").read_text(encoding="utf-8"))["package"]
        notices = {p for pattern in ("LICENSE*", "LICENCE*", "COPYING*", "NOTICE*", "COPYRIGHT*") for p in directory.glob(pattern) if p.is_file()}
        extra = meta.get("license-file")
        if extra and (directory / extra).resolve().is_relative_to(directory) and (directory / extra).is_file():
            notices.add(directory / extra)
        references = []
        for notice in sorted(notices):
            content = notice.read_bytes()
            digest = sha256(content)
            if digest not in texts:
                archive.writestr(f"notices/text/{digest}.txt", content)
                texts.add(digest)
            references.append(digest)
        index.append(f"{name} {version} | {meta.get('license') or extra or ''} | {','.join(references)}")
    archive.writestr("notices/iroh-dependency-licenses.txt", "\n".join(index) + "\n")


def vc_directory():
    for key in ("ProgramFiles", "ProgramFiles(x86)"):
        base = Path(os.environ.get(key, "C:/Program Files")) / "Microsoft Visual Studio"
        candidates = list(base.glob("*/*/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT/vcruntime140.dll"))
        if candidates:
            return sorted(candidates)[-1].parent
    raise FileNotFoundError("Specify the Microsoft VC redistributable CRT folder with -VCRuntimeDirectory.")


def git_mingw():
    git = shutil.which("git.exe")
    if not git:
        raise FileNotFoundError("Specify the Git for Windows mingw64 folder with -GitOpenSslDirectory.")
    return Path(git).resolve().parents[1] / "mingw64"


def write_desktop(archive, desktop, flutter_sdk):
    required = (
        "CloverTap.exe", "flutter_windows.dll", "libexec/CloverTapBridge.exe",
        "data/app.so", "data/icudtl.dat", "data/flutter_assets/AssetManifest.bin",
        "data/flutter_assets/NOTICES.Z",
    )
    if missing := [name for name in required if not (desktop / name).is_file()]:
        raise ValueError(f"Incomplete Flutter desktop staging directory {desktop}: {', '.join(missing)}")
    for name in required[:3]:
        archive.write(desktop / name, name)
    if (desktop / "native_assets.json").is_file():
        archive.write(desktop / "native_assets.json", "native_assets.json")
    for dll in sorted(desktop.glob("*.dll")):
        if dll.name not in required:
            archive.write(dll, dll.name)
    for asset in sorted((desktop / "data").rglob("*")):
        if asset.is_file():
            archive.write(asset, asset.relative_to(desktop).as_posix())
    license_file = desktop / "license.windows_flutter.md"
    if not license_file.is_file() and flutter_sdk:
        license_file = flutter_sdk / "bin/cache/artifacts/engine/windows-x64-release/license.windows_flutter.md"
    if not license_file.is_file():
        raise FileNotFoundError("Supply the release Flutter engine notice in staging or specify -FlutterSdk.")
    archive.write(license_file, "notices/license.windows_flutter.md")


def verify(archive_path, temp):
    with zipfile.ZipFile(archive_path) as archive:
        names = archive.namelist()
        if len(names) != len(set(names)) or archive.testzip():
            raise ValueError("Archive failed CRC or contains duplicate entries.")
        for name in names:
            path = PurePosixPath(name)
            state_files = {"phone.json", "identity.json", "iroh.secret", "projects.json", "tools.json", ".env", "desktop-lan.txt"}
            if path.is_absolute() or ".." in path.parts or path.name.lower() in state_files or path.suffix.lower() in {".pem", ".key", ".pfx", ".jsonl"}:
                raise ValueError(f"Unexpected release file: {name}")
        archive.extractall(temp)
    env = os.environ.copy()
    for key in ("NODE_OPTIONS", "NODE_PATH"):
        env.pop(key, None)
    env["PATH"] = str(Path(os.environ["SystemRoot"]) / "System32")
    env["AGENT_MONITOR_OPENSSL"] = str(temp / "runtime/openssl/openssl.exe")
    env["OPENSSL_CONF"] = str(temp / "runtime/openssl/openssl.cnf")
    smoke = """
        import {Identity} from './identity.ts'; import sharp from 'sharp';
        import {remoteQrModules} from './pair-window.ts';
        const identity = new Identity(process.argv[1]);
        if (identity.fingerprint.length !== 64 || !remoteQrModules('test').includes('1')) process.exit(1);
        const bytes = await sharp({create:{width:1,height:1,channels:3,background:'white'}}).webp().toBuffer();
        if ((await sharp(bytes).metadata()).format !== 'webp') process.exit(1);
    """
    subprocess.run([temp / "runtime/node.exe", "--input-type=module", "-e", smoke, temp / "synthetic-test-state"],
                   env=env, cwd=temp / "server", check=True, timeout=45)
    print("Verified ZIP, unpacked runtime, new certificate, QR generation and image conversion with clean PATH.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rust-notices-only", type=Path, help="Write the locked Rust dependency notices ZIP.")
    parser.add_argument("--iroh", type=Path, default=DIST / "clover-iroh.exe")
    parser.add_argument("--desktop", type=Path, default=DIST / "CloverTap-Desktop")
    parser.add_argument("--manager", type=Path, help="Desktop executable inside the staged Flutter bundle, for compatibility.")
    parser.add_argument("--flutter-sdk", type=Path, default=os.environ.get("FLUTTER_ROOT"))
    version_match = re.search(r"^version:\s*([\d.]+)", (ROOT / "desktop/flutter/pubspec.yaml").read_text(encoding="utf-8"), re.M)
    parser.add_argument("--output", type=Path, default=DIST / f"CloverTap-v{version_match[1]}-Windows.zip")
    parser.add_argument("--node", type=Path, default=shutil.which("node.exe"))
    parser.add_argument("--node-metadata", type=Path, help="Offline Node-LICENSE.txt and Node-SHA256.txt for the selected Node version.")
    parser.add_argument("--openssl", type=Path, help="Git for Windows mingw64 directory.")
    parser.add_argument("--vc-runtime", type=Path)
    parser.add_argument("--npm-cache", type=Path, default=Path(os.environ["LOCALAPPDATA"]) / "npm-cache")
    args = parser.parse_args()
    if args.rust_notices_only:
        output = args.rust_notices_only.resolve()
        output.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".clovertap-notices-", dir=output.parent) as temp:
            archive_path = Path(temp) / "notices.zip"
            with zipfile.ZipFile(archive_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
                write_rust_notices(archive)
            os.replace(archive_path, output)
        return
    if not args.node:
        parser.error("Set -NodeExecutable to a Windows x64 Node installation.")
    openssl = args.openssl or git_mingw()
    crt = args.vc_runtime or vc_directory()
    desktop = args.manager.resolve().parent if args.manager else args.desktop.resolve()
    output = args.output.resolve()
    if output.suffix.lower() != ".zip":
        parser.error("Output must end in .zip.")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".clovertap-pack-", dir=output.parent) as build:
        archive_path = Path(build) / "release.zip"
        with zipfile.ZipFile(archive_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
            write_desktop(archive, desktop, args.flutter_sdk)
            archive.write(args.iroh, "dist/clover-iroh.exe")
            archive.write(crt / "vcruntime140.dll", "dist/vcruntime140.dll")
            for name in ("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll"):
                if not (desktop / name).is_file():
                    archive.write(crt / name, name)
            archive.write(SERVER / "QUICKSTART-Windows.md", "README-Windows.md")
            archive.write(ROOT / "LICENSE", "LICENSE")
            archive.write(ROOT / "start-windows.ps1", "start-windows.ps1")
            for name in SERVICE_FILES:
                archive.write(SERVER / name, "server/" + name)
            write_node(archive, args.node.resolve(), args.node_metadata)
            for binary in ("openssl.exe", "libcrypto-3-x64.dll", "libssl-3-x64.dll"):
                archive.write(openssl / "bin" / binary, "runtime/openssl/" + binary)
            archive.write(openssl / "etc/ssl/openssl.cnf", "runtime/openssl/openssl.cnf")
            archive.write(openssl / "share/licenses/openssl/LICENSE", "notices/OpenSSL-LICENSE.txt")
            write_packages(archive, args.npm_cache)
            write_rust_notices(archive)
        verify(archive_path, Path(build) / "unpacked")
        os.replace(archive_path, output)
    print(f"{output}: {output.stat().st_size} bytes, SHA256 {sha256(output.read_bytes())}")


if __name__ == "__main__":
    main()
