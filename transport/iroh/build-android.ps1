param(
    [Parameter(Mandatory)][string]$Ndk,
    [ValidateSet('arm64-v8a', 'x86_64', 'armeabi-v7a')][string]$Abi = 'arm64-v8a',
    [string]$BuildRoot = (Join-Path ([IO.Path]::GetTempPath()) 'clovertap-iroh-build'),
    [int]$Jobs = 6
)
$ErrorActionPreference = 'Stop'
$target = @{
    'arm64-v8a' = 'aarch64-linux-android'
    'x86_64' = 'x86_64-linux-android'
    'armeabi-v7a' = 'armv7-linux-androideabi'
}[$Abi]
$clangTarget = $target.Replace('armv7-', 'armv7a-') + '24'
$bin = Join-Path $Ndk 'toolchains/llvm/prebuilt/windows-x86_64/bin'
$clang = (Resolve-Path (Join-Path $bin 'clang.exe')).Path
$targetKey = $target.Replace('-', '_')
$cargoPrefix = 'CARGO_TARGET_' + $targetKey.ToUpperInvariant()
[Environment]::SetEnvironmentVariable($cargoPrefix + '_LINKER', $clang)
[Environment]::SetEnvironmentVariable($cargoPrefix + '_RUSTFLAGS', "-C link-arg=--target=$clangTarget -C link-arg=-Wl,-z,max-page-size=16384")
[Environment]::SetEnvironmentVariable('CC_' + $targetKey, $clang)
[Environment]::SetEnvironmentVariable('AR_' + $targetKey, (Join-Path $bin 'llvm-ar.exe'))
[Environment]::SetEnvironmentVariable('CFLAGS_' + $targetKey, "--target=$clangTarget")
# The NDK on Windows may encode response-file paths in the system codepage.
# An ASCII target directory keeps its linker usable from a Chinese checkout.
$targetDir = Join-Path $BuildRoot "build-$Abi"
& cargo build --locked --manifest-path (Join-Path $PSScriptRoot 'Cargo.toml') --release --lib --target $target --target-dir $targetDir --jobs $Jobs
if ($LASTEXITCODE) { exit $LASTEXITCODE }
$outDir = Join-Path $PSScriptRoot "../../mobile/android/app/src/main/jniLibs/$Abi"
[IO.Directory]::CreateDirectory($outDir) | Out-Null
Copy-Item -LiteralPath (Join-Path $targetDir "$target/release/libclover_iroh.so") -Destination $outDir -Force
