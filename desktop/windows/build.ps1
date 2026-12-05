param([string]$OutputFile = (Join-Path $PSScriptRoot '..\..\dist\CloverTap.exe'), [string]$IconOutput)
$ErrorActionPreference = 'Stop'
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputFile)
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($output)) | Out-Null
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
$iconPath = Join-Path $PSScriptRoot '../flutter/windows/runner/resources/app_icon.ico'
if ($IconOutput) { Copy-Item -LiteralPath $iconPath -Destination $IconOutput }
$sources = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cs' | ForEach-Object FullName)
& $csc /nologo /target:winexe /platform:anycpu /optimize+ /codepage:65001 "/win32icon:$iconPath" "/win32manifest:$PSScriptRoot\CloverTap.manifest" "/out:$output" /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Web.Extensions.dll @sources
if ($LASTEXITCODE -ne 0) { throw 'CloverTap desktop compilation failed.' }
Get-Item -LiteralPath $output | Select-Object FullName,Length
