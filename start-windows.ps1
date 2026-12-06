param(
    [string[]]$ProjectRoot,
    [switch]$ChooseProjects,
    [string]$LanAddress,
    [ValidateRange(1024, 65535)][int]$Port = 47831,
    [string]$CodexHome,
    [string]$StateDirectory,
    [string]$OpenCodeUrl,
    [switch]$Iroh,
    [switch]$PrivateStdio,
    [switch]$PairWindow
)

$ErrorActionPreference = 'Stop'
$runtime = Join-Path $PSScriptRoot 'runtime'
$bundledNode = Join-Path $runtime 'node.exe'
$node = if (Test-Path -LiteralPath $bundledNode -PathType Leaf) { $bundledNode } else { (Get-Command node.exe).Source }
$entry = Join-Path $PSScriptRoot 'server\main.ts'
$serverArgs = @('--port', $Port)
foreach ($root in $ProjectRoot) { $serverArgs += @('--project', (Resolve-Path -LiteralPath $root).Path) }
if ($ChooseProjects) { $serverArgs += '--choose-projects' }
if ($LanAddress) { $serverArgs += @('--lan', $LanAddress) } else { $serverArgs += '--auto-lan' }
if ($CodexHome) { $serverArgs += @('--codex-home', $CodexHome) }
if ($StateDirectory) { $serverArgs += @('--state-dir', $StateDirectory) }
# The service uses this legacy option when its state directory has no tools.json.
if ($OpenCodeUrl) { $serverArgs += @('--opencode-url', $OpenCodeUrl) }
if ($Iroh) { $serverArgs += '--iroh' }
if ($PrivateStdio) { $serverArgs += '--private-stdio' }
if ($PairWindow) { $serverArgs += '--pair-window' }

$bundledOpenSsl = Join-Path $runtime 'openssl\openssl.exe'
$bundledOpenSslConf = Join-Path $runtime 'openssl\openssl.cnf'
$priorOpenSsl = $env:AGENT_MONITOR_OPENSSL
$priorOpenSslConf = $env:OPENSSL_CONF
try {
    if ((Test-Path -LiteralPath $bundledOpenSsl -PathType Leaf) -and (Test-Path -LiteralPath $bundledOpenSslConf -PathType Leaf)) {
        $env:AGENT_MONITOR_OPENSSL = $bundledOpenSsl
        $env:OPENSSL_CONF = $bundledOpenSslConf
    }
    & $node $entry @serverArgs
    $exitCode = $LASTEXITCODE
} finally {
    $env:AGENT_MONITOR_OPENSSL = $priorOpenSsl
    $env:OPENSSL_CONF = $priorOpenSslConf
}
exit $exitCode
