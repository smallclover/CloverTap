use std::{
    collections::HashMap,
    ffi::{CStr, c_char},
    net::Ipv4Addr,
    sync::{LazyLock, Mutex, OnceLock},
    time::Duration,
};

use anyhow::{Context, Result, ensure};
use iroh::{
    Endpoint, EndpointAddr, EndpointId, RelayMode, RelayUrl,
    endpoint::{Connection, RecvStream, SendStream, presets},
};
use tokio::{
    io::{copy_bidirectional, join},
    net::{TcpListener, TcpStream},
    runtime::{Builder, Runtime},
    sync::oneshot,
    time::timeout,
};

pub const ALPN: &[u8] = b"clovertap/monitor/1";
const DIAL_TIMEOUT: Duration = Duration::from_secs(16);

pub fn custom_relay(origin: &str) -> Result<RelayUrl> {
    ensure!(origin.len() <= 240, "relay origin is too long");
    let authority = origin
        .get(8..)
        .filter(|_| {
            origin
                .get(..8)
                .is_some_and(|prefix| prefix.eq_ignore_ascii_case("https://"))
        })
        .context("relay origin requires HTTPS")?;
    let authority = authority.strip_suffix('/').unwrap_or(authority);
    let host = if let Some((host, port)) = authority.split_once(':') {
        ensure!(
            !port.starts_with('0')
                && port.bytes().all(|byte| byte.is_ascii_digit())
                && port.parse::<u16>().is_ok(),
            "invalid relay port"
        );
        host
    } else {
        authority
    };
    let host = host.strip_suffix('.').unwrap_or(host);
    ensure!(
        host.split('.').all(|label| {
            let bytes = label.as_bytes();
            bytes.len() <= 63
                && bytes.first().is_some_and(u8::is_ascii_alphanumeric)
                && bytes.last().is_some_and(u8::is_ascii_alphanumeric)
                && bytes
                    .iter()
                    .all(|byte| byte.is_ascii_alphanumeric() || *byte == b'-')
        }),
        "relay origin requires a DNS hostname"
    );
    let url: RelayUrl = origin.parse()?;
    ensure!(
        url.domain().is_some() && url.path() == "/",
        "invalid relay origin"
    );
    Ok(url)
}

fn client_relay(origin: &str, custom: bool) -> Result<Option<RelayUrl>> {
    if custom {
        return custom_relay(origin).map(Some);
    }
    if origin.is_empty() {
        return Ok(None);
    }
    let relay = origin.parse()?;
    ensure!(
        RelayMode::Default.relay_map().contains(&relay),
        "relay is not in Iroh's public production relay map"
    );
    Ok(Some(relay))
}

/// Let Iroh inspect the active Android network and system DNS after Wi-Fi/cellular
/// changes. A GlobalRef to the Application (never the Activity) lives as long
/// as this library; a local JNI reference would expire when the call returns.
#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
pub extern "system" fn Java_cn_agentmonitor_agent_1monitor_MainActivity_initIrohNetwork(
    mut env: jni::JNIEnv<'_>,
    _activity: jni::objects::JObject<'_>,
    context: jni::objects::JObject<'_>,
) {
    static INIT: std::sync::Once = std::sync::Once::new();
    let result = (|| -> jni::errors::Result<()> {
        let vm = env.get_java_vm()?;
        let context = env.new_global_ref(context)?;
        INIT.call_once(move || {
            unsafe {
                iroh::dns::install_android_jni_context(
                    vm.get_java_vm_pointer().cast(),
                    context.as_obj().as_raw().cast(),
                );
            }
            std::mem::forget(context);
        });
        Ok(())
    })();
    if result.is_err() {
        let _ = env.throw_new(
            "java/lang/IllegalStateException",
            "Unable to initialize Iroh Android network context",
        );
    }
}

/// A stream carries exactly one HTTPS connection, including the original TLS
/// handshake. Neither this bridge nor an Iroh relay terminates application TLS.
pub async fn forward(
    mut socket: TcpStream,
    (sender, receiver): (SendStream, RecvStream),
) -> std::io::Result<()> {
    socket.set_nodelay(true)?;
    copy_bidirectional(&mut socket, &mut join(receiver, sender)).await?;
    Ok(())
}

struct Client {
    connection: Connection,
    stop: oneshot::Sender<()>,
}

static RUNTIME: OnceLock<Option<Runtime>> = OnceLock::new();
static CLIENTS: LazyLock<Mutex<HashMap<u16, Client>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

fn runtime() -> Option<&'static Runtime> {
    RUNTIME
        .get_or_init(|| {
            Builder::new_multi_thread()
                .worker_threads(2)
                .enable_all()
                .build()
                .ok()
        })
        .as_ref()
}

/// 0 = undetermined, 1 = selected IP path, 2 = selected relay path,
/// 3 = no live connection. An available but inactive IP path is not direct.
pub fn selected_path(connection: &Connection) -> i32 {
    if connection.close_reason().is_some() {
        return 3;
    }
    let paths = connection.paths();
    let Some(path) = paths.iter().find(|path| path.is_selected()) else {
        return 0;
    };
    if path.is_ip() {
        1
    } else if path.is_relay() {
        2
    } else {
        0
    }
}

async fn open(
    endpoint_id: EndpointId,
    relay_url: Option<RelayUrl>,
    relay_only: bool,
    custom: bool,
) -> Result<u16> {
    let mut builder = Endpoint::builder(presets::N0).relay_mode(RelayMode::Default);
    if custom {
        let relay = relay_url.clone().context("missing custom relay")?;
        builder = builder
            .clear_address_lookup()
            .relay_mode(RelayMode::custom([relay]));
    }
    if relay_only {
        builder = builder.clear_ip_transports();
    }
    let endpoint = builder.bind().await?;
    let mut target = EndpointAddr::new(endpoint_id);
    if let Some(relay) = relay_url {
        target = target.with_relay_url(relay);
    }
    let connection = endpoint.connect(target, ALPN).await?;
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).await?;
    let port = listener.local_addr()?.port();
    let (stop, shutdown) = oneshot::channel();
    CLIENTS.lock().expect("client registry").insert(
        port,
        Client {
            connection: connection.clone(),
            stop,
        },
    );
    tokio::spawn(serve_client(endpoint, connection, listener, shutdown));
    Ok(port)
}

async fn serve_client(
    endpoint: Endpoint,
    connection: Connection,
    listener: TcpListener,
    mut stop: oneshot::Receiver<()>,
) {
    loop {
        tokio::select! {
            _ = &mut stop => break,
            socket = listener.accept() => {
                let Ok((socket, _)) = socket else { break };
                if connection.close_reason().is_some() { continue }
                let connection = connection.clone();
                tokio::spawn(async move {
                    if let Ok(streams) = connection.open_bi().await {
                        let _ = forward(socket, streams).await;
                    }
                });
            }
        }
    }
    connection.close(0u32.into(), b"client closed");
    endpoint.close().await;
}

/// Opens only a loopback listener after the peer completed its authenticated Iroh
/// handshake. Local callers still need the QR-pinned TLS identity and app token.
///
/// # Safety
/// Non-null pointers must point to NUL-terminated UTF-8 for the duration of the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn clover_iroh_open(
    endpoint_id: *const c_char,
    relay_url: *const c_char,
    flags: i32,
) -> i32 {
    if endpoint_id.is_null() {
        return -1;
    }
    let connect = || -> Result<u16> {
        let id = unsafe { CStr::from_ptr(endpoint_id) }.to_str()?.parse()?;
        let relay = if relay_url.is_null() {
            ""
        } else {
            unsafe { CStr::from_ptr(relay_url) }.to_str()?
        };
        ensure!(flags & !3 == 0, "unknown Iroh connection flags");
        let custom = flags & 2 != 0;
        let relay = client_relay(relay, custom)?;
        let rt = runtime().context("no Tokio runtime")?;
        rt.block_on(async { timeout(DIAL_TIMEOUT, open(id, relay, flags & 1 != 0, custom)).await? })
    };
    connect().map_or(-1, i32::from)
}

#[unsafe(no_mangle)]
pub extern "C" fn clover_iroh_path(port: i32) -> i32 {
    let Ok(port) = u16::try_from(port) else {
        return 3;
    };
    CLIENTS
        .lock()
        .expect("client registry")
        .get(&port)
        .map_or(3, |client| selected_path(&client.connection))
}

#[unsafe(no_mangle)]
pub extern "C" fn clover_iroh_close(port: i32) {
    if let Ok(port) = u16::try_from(port) {
        if let Some(client) = CLIENTS.lock().expect("client registry").remove(&port) {
            let _ = client.stop.send(());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    #[test]
    fn custom_relay_is_opt_in_and_only_accepts_https_dns_origins() -> Result<()> {
        let custom = "https://relay.example.test:8443/";
        assert_eq!(client_relay(custom, true)?.unwrap().as_str(), custom);
        assert!(client_relay(custom, false).is_err());
        assert!(client_relay("", false)?.is_none());
        assert!(client_relay("", true).is_err());
        let official = RelayMode::Default
            .relay_map()
            .urls::<Vec<_>>()
            .into_iter()
            .next()
            .context("production relay")?;
        assert!(client_relay(official.as_str(), false)?.is_some());
        for origin in [
            "http://relay.example.test",
            "https://127.0.0.1",
            "https://0x7f.1",
            "https://[::1]",
            "https://relay.example.test/extra",
            "https://relay.example.test/.",
            "https://relay.example.test/?secret",
            "https://relay.example.test/#",
            "https://user@relay.example.test",
            "https://relay.example.test:0",
            "https://relay.example.test:65536",
            "https://bad_host.example.test",
        ] {
            assert!(client_relay(origin, true).is_err(), "{origin}");
        }
        Ok(())
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn actual_quic_stream_preserves_bidirectional_bytes_and_reports_direct_path() -> Result<()>
    {
        let server = Endpoint::builder(presets::Minimal)
            .alpns(vec![ALPN.to_vec()])
            .bind()
            .await?;
        let client = Endpoint::bind(presets::Minimal).await?;
        let origin = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).await?;
        let origin_addr = origin.local_addr()?;
        let tcp_in = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).await?;
        let local_addr = tcp_in.local_addr()?;
        let accept = async {
            let connection = server.accept().await.context("server closed")?.await?;
            let pair = connection.accept_bi().await?;
            forward(TcpStream::connect(origin_addr).await?, pair).await?;
            connection.closed().await;
            Ok::<_, anyhow::Error>(())
        };
        let dial = async {
            let conn = client.connect(server.addr(), ALPN).await?;
            let (tcp, _) = tcp_in.accept().await?;
            forward(tcp, conn.open_bi().await?).await?;
            ensure_direct(&conn).await?;
            conn.close(0u32.into(), b"done");
            Ok::<_, anyhow::Error>(())
        };
        let application = async {
            let (mut tcp, _) = origin.accept().await?;
            let mut request = [0; 6];
            tcp.read_exact(&mut request).await?;
            assert_eq!(&request, b"TLS-IN");
            tcp.write_all(b"TLS-OUT").await?;
            tcp.shutdown().await?;
            Ok::<_, anyhow::Error>(())
        };
        let phone = async {
            let mut tcp = TcpStream::connect(local_addr).await?;
            tcp.write_all(b"TLS-IN").await?;
            tcp.shutdown().await?;
            let mut reply = Vec::new();
            tcp.read_to_end(&mut reply).await?;
            assert_eq!(reply, b"TLS-OUT");
            Ok::<_, anyhow::Error>(())
        };
        timeout(Duration::from_secs(12), async {
            tokio::try_join!(accept, dial, application, phone)
        })
        .await??;
        Ok(())
    }

    async fn ensure_direct(connection: &Connection) -> Result<()> {
        timeout(Duration::from_secs(2), async {
            while selected_path(connection) != 1 {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
        })
        .await?;
        Ok(())
    }
}
