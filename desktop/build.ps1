param(
    [string]$FlutterRoot = $env:FLUTTER_ROOT,
    [string]$Destination = (Join-Path $PSScriptRoot '..\dist\CloverTap-Desktop'),
    [string]$BuildRoot,
    [switch]$StageOnly
)
$ErrorActionPreference = 'Stop'
if (!$FlutterRoot) {
    $flutter = Get-Command flutter.bat -ErrorAction SilentlyContinue
    if (!$flutter) { throw 'Pass -FlutterRoot or set FLUTTER_ROOT to the installed Flutter SDK.' }
    $FlutterRoot = Split-Path -Parent (Split-Path -Parent $flutter.Source)
}
$sdk = (Resolve-Path -LiteralPath $FlutterRoot).ProviderPath
$env:FLUTTER_ROOT = $sdk
$project = Join-Path $PSScriptRoot 'flutter'
foreach ($group in @('models', 'tools')) {
    $assets = Join-Path $project "assets\$group"
    New-Item -ItemType Directory -Force -Path $assets | Out-Null
    Copy-Item -Path (Join-Path $PSScriptRoot "..\mobile\assets\$group\*") -Destination $assets
}
$sourceProject = $project
if (!$BuildRoot -and $project -match '[^\x00-\x7f]') {
    $BuildRoot = Join-Path ([IO.Path]::GetTempPath()) 'CloverTap-Flutter-build'
}
if ($BuildRoot) {
    if ($BuildRoot -match '[^\x00-\x7f]') { throw 'Choose an ASCII-only -BuildRoot for the Flutter AOT compiler.' }
    $project = Join-Path $BuildRoot 'desktop\flutter'
    $package = Join-Path $BuildRoot 'shared\clovertap_about'
    foreach ($dir in @($project,$package,"$project\windows\flutter")) { New-Item -Force -ItemType Directory $dir | Out-Null }
    foreach ($name in @('lib','assets','test','pubspec.yaml','pubspec.lock','analysis_options.yaml')) {
        Copy-Item -LiteralPath (Join-Path $sourceProject $name) -Destination $project -Recurse -Force
    }
    Copy-Item -LiteralPath "$sourceProject\windows\runner" -Destination "$project\windows" -Recurse -Force
    Copy-Item -LiteralPath "$sourceProject\windows\CMakeLists.txt" -Destination "$project\windows" -Force
    Copy-Item -LiteralPath "$sourceProject\windows\flutter\CMakeLists.txt" -Destination "$project\windows\flutter" -Force
    foreach ($name in @('lib','assets','pubspec.yaml')) {
        Copy-Item -LiteralPath (Join-Path "$PSScriptRoot\..\shared\clovertap_about" $name) -Destination $package -Recurse -Force
    }
}
$release = Join-Path $project 'build\windows\x64\runner\Release'
if (!$StageOnly) {
    Push-Location $project
    try {
        & "$sdk\bin\flutter.bat" --no-version-check pub get --offline
        if ($LASTEXITCODE) { & "$sdk\bin\flutter.bat" --no-version-check pub get }
        if ($LASTEXITCODE) { throw 'Failed resolving Flutter dependencies.' }
        & "$sdk\bin\flutter.bat" --no-version-check build windows --release --no-pub
        if ($LASTEXITCODE) { throw 'Failed compiling Flutter Windows.' }
    } finally { Pop-Location }
}
if (!(Test-Path -LiteralPath (Join-Path $release 'CloverTap.exe'))) { throw 'Flutter release executable missing.' }
if ($BuildRoot) {
    $nativeRelease = Join-Path $sourceProject 'build\windows\x64\runner\Release'
    New-Item -Force -ItemType Directory $nativeRelease | Out-Null
    Copy-Item -Path (Join-Path $release '*') -Destination $nativeRelease -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $Destination | Out-Null
$output = (Resolve-Path -LiteralPath $Destination).ProviderPath
Copy-Item -Path (Join-Path $release '*') -Destination $output -Recurse -Force
Copy-Item -LiteralPath "$sdk\bin\cache\artifacts\engine\windows-x64-release\license.windows_flutter.md" -Destination $output -Force
$bin = New-Item -ItemType Directory -Force -Path (Join-Path $output 'libexec')
$sources = @('bridge\Bridge.cs','bridge\ToolSettings.cs','windows\Options.cs','windows\LocalConfig.cs','windows\Service.cs') | ForEach-Object {
    (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot $_)).ProviderPath
}
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo /codepage:65001 /target:winexe /optimize+ /main:CloverTap.Bridge "/out:$($bin.FullName)\CloverTapBridge.exe" /r:System.Windows.Forms.dll /r:System.Web.Extensions.dll /r:System.Security.dll @sources
if ($LASTEXITCODE) { throw 'Failed compiling Windows service bridge.' }
Get-Item -LiteralPath (Join-Path $output 'CloverTap.exe') | Select-Object FullName,Length
