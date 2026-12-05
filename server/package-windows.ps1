<#
.SYNOPSIS
Build the Windows x64 desktop ZIP. The released app requires no developer tools.
.DESCRIPTION
On the build PC, build the Flutter Windows desktop staging bundle and the Windows transport first.
Use Python 3.11+, official x64 Node 24+, Git for Windows, the Visual C++ redistributable
CRT folder and the Cargo registry used for the native build. The packager verifies the
Node release and npm lockfile hashes, and tests certificate creation with a clean PATH.
For an offline build, pass -NodeMetadataDirectory containing Node-LICENSE.txt (the
matching Node git tag LICENSE) and Node-SHA256.txt (the version's SHASUMS256.txt).
Fetch server npm dependencies once to populate the cache.
#>
param(
    [string]$IrohExecutable,
    [string]$OutputFile,
    [string]$ManagerExecutable,
    [string]$DesktopDirectory,
    [string]$FlutterSdk,
    [string]$NodeExecutable,
    [string]$NodeMetadataDirectory,
    [string]$GitOpenSslDirectory,
    [string]$VCRuntimeDirectory,
    [string]$NpmCache,
    [string]$PythonExecutable = 'python'
)

$ErrorActionPreference = 'Stop'
$arguments = @((Join-Path $PSScriptRoot 'package_windows.py'))
$options = @{
    IrohExecutable = '--iroh'; OutputFile = '--output'; ManagerExecutable = '--manager'
    DesktopDirectory = '--desktop'; FlutterSdk = '--flutter-sdk'
    NodeExecutable = '--node'; NodeMetadataDirectory = '--node-metadata'
    GitOpenSslDirectory = '--openssl'; VCRuntimeDirectory = '--vc-runtime'; NpmCache = '--npm-cache'
}
foreach ($key in $options.Keys) {
    if ($PSBoundParameters.ContainsKey($key)) { $arguments += @($options[$key], $PSBoundParameters[$key]) }
}
& $PythonExecutable @arguments
exit $LASTEXITCODE
