param([string]$OutputFile = (Join-Path $PSScriptRoot '..\..\dist\CloverTap.exe'), [string]$IconOutput)
$ErrorActionPreference = 'Stop'
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputFile)
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($output)) | Out-Null
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
$iconPath = Join-Path ([IO.Path]::GetTempPath()) ('clovertap-icon-' + [guid]::NewGuid().ToString('N') + '.ico')
try {
    Add-Type -AssemblyName System.Drawing
    $images = @()
    foreach ($size in @(16, 32, 48, 64, 128, 256)) {
        $bmp = New-Object Drawing.Bitmap $size,$size
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = 'AntiAlias'
        $g.ScaleTransform($size / 100.0, $size / 100.0)
        $brush = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(32,104,77))
        foreach ($angle in @(-110, 0, 110)) {
            $saved = $g.Save()
            $g.TranslateTransform(50, 50)
            $g.RotateTransform($angle)
            $leaf = New-Object Drawing.Drawing2D.GraphicsPath
            $leaf.AddBezier(0, 3, -20, -8, -30, -38, -14, -42)
            $leaf.AddBezier(-14, -42, -6, -45, -2, -41, 0, -37)
            $leaf.AddBezier(0, -37, 3, -42, 11, -46, 18, -40)
            $leaf.AddBezier(18, -40, 31, -25, 12, -5, 0, 3)
            $leaf.CloseFigure()
            $g.FillPath($brush, $leaf)
            $leaf.Dispose(); $g.Restore($saved)
        }
        $pen = New-Object Drawing.Pen $brush,6
        $pen.EndCap = 'Round'
        $g.DrawBezier($pen, 50, 49, 51, 70, 67, 79, 58, 91)
        $stream = New-Object IO.MemoryStream
        $bmp.Save($stream,[Drawing.Imaging.ImageFormat]::Png)
        $images += [pscustomobject]@{ Size=$size; Data=$stream.ToArray() }
        $stream.Dispose(); $brush.Dispose(); $pen.Dispose(); $g.Dispose(); $bmp.Dispose()
    }
    $writer = New-Object IO.BinaryWriter ([IO.File]::Create($iconPath))
    try {
        $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$images.Count)
        $offset = 6 + 16 * $images.Count
        foreach ($img in $images) {
            $writer.Write([byte]($img.Size % 256)); $writer.Write([byte]($img.Size % 256))
            $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]32)
            $writer.Write([uint32]$img.Data.Length); $writer.Write([uint32]$offset)
            $offset += $img.Data.Length
        }
        foreach ($img in $images) { $writer.Write([byte[]]$img.Data) }
    } finally { $writer.Dispose() }
    if ($IconOutput) { Copy-Item -LiteralPath $iconPath -Destination $IconOutput }
    $sources = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cs' | ForEach-Object FullName)
    & $csc /nologo /target:winexe /platform:anycpu /optimize+ /codepage:65001 "/win32icon:$iconPath" "/win32manifest:$PSScriptRoot\CloverTap.manifest" "/out:$output" /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Web.Extensions.dll @sources
    if ($LASTEXITCODE -ne 0) { throw 'CloverTap desktop compilation failed.' }
    Get-Item -LiteralPath $output | Select-Object FullName,Length
} finally { if (Test-Path -LiteralPath $iconPath) { Remove-Item -LiteralPath $iconPath -Force } }
