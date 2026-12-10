# CloverTap Iroh transport

Both endpoints use Iroh 1.6.0 and ALPN `clovertap/monitor/1`. They default to the public N0 relay map. A Windows-configured custom HTTPS relay uses a single-entry relay map with public address discovery disabled at both ends. Each QUIC bidirectional stream carries one existing application HTTPS connection. The monitor pins its own TLS certificate and enforces bearer authorization and revocation. The host chooses the fixed loopback destination.

## Windows

Build with `cargo build --release --locked`. Copy `target/release/clover-iroh.exe` beside the Windows distribution. The host starts `clover-iroh.exe serve --state-dir DIR --port PORT`, where PORT is the monitor's dedicated TLS listener on 127.0.0.1. DIR must be private to the Windows account and persistent across service restarts. It contains the binary private key in `iroh.secret`.

The process emits a JSON readiness line with `type` set to `ready`, the public `endpointId` and, when already known, `relayUrl`. A subsequent `ready` updates that hint when the home relay appears or changes. When the URL is absent, the client resolves the endpoint ID via N0 discovery. Readiness announces the local endpoint. End-to-end reachability is determined by connecting to it.

## Android

Install the `aarch64-linux-android` Rust target and run `build-android.ps1 -Ndk PATH -Abi arm64-v8a` for the default Android release build. For a separate x86_64 test APK, install the `x86_64-linux-android` target and rerun the script with `-Abi x86_64`. The script targets Android API 24 and copies each library into the app's matching jniLibs directory. It uses the Windows LLVM tools from Android NDK 27.

Before opening a bridge, `MainActivity.initIrohNetwork(applicationContext)` installs a process-lifetime Application reference and Java VM for Iroh's Android network and DNS configuration. Recreating the Activity preserves the first Application reference.

- `int32_t clover_iroh_open(const char* endpoint_id, const char* relay_url, int32_t flags)` blocks for up to 16 seconds. It returns a positive ephemeral loopback TCP port after the remote handshake, or a negative value on failure. Bit 0 disables IP transports for relay-only testing. Bit 1 selects the explicitly supplied custom HTTPS relay. In default mode an empty relay URL enables ID-only lookup. Call from a worker isolate.
- `int32_t clover_iroh_path(int32_t port)` samples the live QUIC connection's selected path. Results are 0 for undetermined, 1 for IP/direct, 2 for relay, and 3 for closed. Paths can change during an active connection.
- `void clover_iroh_close(int32_t port)` releases the local listener, remote connection and Iroh endpoint.

`cargo test --release --locked --lib` checks both directions of a real direct local QUIC stream. A `clover_iroh.dll` with the same C ABI is produced by the Windows build for integration tests with the signed-release binaries.
