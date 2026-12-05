use std::{
    env, fs,
    io::{ErrorKind, Write},
    net::Ipv4Addr,
    path::{Path, PathBuf},
    sync::Arc,
    time::Duration,
};

use anyhow::{Context, Result, bail, ensure};
use clover_iroh::{ALPN, custom_relay, forward};
use iroh::{
    Endpoint, EndpointAddr, RelayMode, RelayUrl, SecretKey, Watcher,
    endpoint::{Connection, presets},
};
use serde_json::json;
use tokio::{net::TcpStream, sync::Semaphore, time::timeout};

fn load_key(dir: &Path) -> Result<SecretKey> {
    fs::create_dir_all(dir).context("create identity directory")?;
    let identity = dir.join("iroh.secret");
    let read = || -> Result<SecretKey> {
        let bytes: [u8; 32] = fs::read(&identity)?
            .try_into()
            .map_err(|_| anyhow::anyhow!("invalid Iroh key length"))?;
        Ok(SecretKey::from_bytes(&bytes))
    };
    if identity.try_exists()? {
        return read();
    }
    let key = SecretKey::generate();
    // Install a fully written key atomically; racing processes keep the same ID.
    let tmp = dir.join(format!("iroh.{}.tmp", key.public()));
    let mut file = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&tmp)?;
    let result = (|| -> Result<SecretKey> {
        file.write_all(&key.to_bytes())?;
        file.sync_all()?;
        drop(file);
        match fs::hard_link(&tmp, &identity) {
            Ok(()) => Ok(key),
            Err(e) if e.kind() == ErrorKind::AlreadyExists => read(),
            Err(e) => Err(e.into()),
        }
    })();
    let _ = fs::remove_file(tmp);
    result
}

fn args() -> Result<(PathBuf, u16, Option<RelayUrl>)> {
    let mut args = env::args_os().skip(1);
    ensure!(
        args.next().as_deref() == Some(std::ffi::OsStr::new("serve")),
        "expected serve --state-dir DIR --port PORT [--relay HTTPS_ORIGIN]"
    );
    let mut dir = None;
    let mut port = None;
    let mut relay = None;
    while let Some(flag) = args.next() {
        let value = args.next().context("missing option value")?;
        match flag.to_str() {
            Some("--state-dir") if dir.is_none() => dir = Some(PathBuf::from(value)),
            Some("--port") if port.is_none() => {
                port = Some(value.to_str().context("invalid port")?.parse::<u16>()?)
            }
            Some("--relay") if relay.is_none() => {
                relay = Some(custom_relay(
                    value.to_str().context("invalid relay origin")?,
                )?)
            }
            _ => bail!("invalid or repeated option"),
        }
    }
    let port = port.context("missing --port")?;
    ensure!(port >= 1024, "invalid port");
    Ok((dir.context("missing --state-dir")?, port, relay))
}

async fn handle(connection: Connection, port: u16, streams: Arc<Semaphore>) {
    while let Ok(pair) = connection.accept_bi().await {
        let Ok(slot) = streams.clone().try_acquire_owned() else {
            continue;
        };
        tokio::spawn(async move {
            let _slot = slot;
            if let Ok(Ok(tcp)) = timeout(
                Duration::from_secs(3),
                TcpStream::connect((Ipv4Addr::LOCALHOST, port)),
            )
            .await
            {
                let _ = forward(tcp, pair).await;
            }
        });
    }
}

fn announce(addr: &EndpointAddr, custom: Option<&RelayUrl>) -> std::io::Result<()> {
    let mut ready = json!({ "type": "ready", "endpointId": addr.id.to_string() });
    if let Some(relay) = custom {
        ready["relayUrl"] = json!(relay.to_string());
        ready["customRelay"] = json!(true);
    } else if let Some(relay) = addr.relay_urls().next() {
        ready["relayUrl"] = json!(relay.to_string());
    }
    writeln!(std::io::stdout().lock(), "{ready}")?;
    std::io::stdout().flush()
}

#[tokio::main(worker_threads = 2)]
async fn main() -> Result<()> {
    let (dir, port, custom) = args()?;
    let key = load_key(&dir)?;
    let mut builder = Endpoint::builder(presets::N0)
        .secret_key(key)
        .alpns(vec![ALPN.to_vec()])
        .relay_mode(RelayMode::Default);
    if let Some(relay) = &custom {
        builder = builder
            .clear_address_lookup()
            .relay_mode(RelayMode::custom([relay.clone()]));
    }
    let endpoint = builder.bind().await?;
    // Advertise the durable endpoint identity even on a temporarily offline PC.
    let _ = timeout(Duration::from_secs(3), endpoint.online()).await;
    let mut addresses = endpoint.watch_addr();
    let addr = addresses.get();
    announce(&addr, custom.as_ref())?;
    if custom.is_none() {
        tokio::spawn(async move {
            let mut previous: Option<RelayUrl> = addr.relay_urls().next().cloned();
            while let Ok(updated) = addresses.updated().await {
                let relay = updated.relay_urls().next().cloned();
                if relay != previous {
                    if announce(&updated, None).is_err() {
                        break;
                    }
                    previous = relay;
                }
            }
        });
    }

    let clients = Arc::new(Semaphore::new(32));
    let streams = Arc::new(Semaphore::new(128));
    while let Some(incoming) = endpoint.accept().await {
        let Ok(slot) = clients.clone().try_acquire_owned() else {
            incoming.refuse();
            continue;
        };
        let streams = streams.clone();
        tokio::spawn(async move {
            let _slot = slot;
            if let Ok(Ok(connection)) =
                timeout(Duration::from_secs(15), incoming.into_future()).await
            {
                handle(connection, port, streams).await;
            }
        });
    }
    endpoint.close().await;
    Ok(())
}
