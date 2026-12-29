# Rebuild the original PiliDesk glyph with Windows GDI+ and no external assets.
# Render each size from the paths, including native 125% and 150% tray sizes.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$icons = Join-Path (Split-Path $PSScriptRoot -Parent) 'assets/images/logo/ico'
$sizes = @(16, 20, 24, 32, 40, 48, 64, 128, 256)
$frames = @{}
function Get-PiliColor([string] $Hex) {
    [Drawing.ColorTranslator]::FromHtml($Hex)
}
foreach ($size in $sizes) {
    $bitmap = [Drawing.Bitmap]::new($size,$size)
    $g = [Drawing.Graphics]::FromImage($bitmap)
    $surface = [Drawing.Drawing2D.GraphicsPath]::new()
    $letter = [Drawing.Drawing2D.GraphicsPath]::new()
    $accent = [Drawing.Drawing2D.GraphicsPath]::new()
    $fill = [Drawing.Drawing2D.LinearGradientBrush]::new(
        [Drawing.Point]::new(0,0), [Drawing.Point]::new(256,256),
        (Get-PiliColor '#15B9C7'), (Get-PiliColor '#3441C6'))
    $mint = [Drawing.SolidBrush]::new((Get-PiliColor '#88F9DF'))
    $stream = [IO.MemoryStream]::new()
    try {
        $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.ScaleTransform($size/256.0, $size/256.0)
        $surface.AddArc(8,8,116,116,180,90)
        $surface.AddArc(132,8,116,116,270,90)
        $surface.AddArc(132,132,116,116,0,90)
        $surface.AddArc(8,132,116,116,90,90)
        $surface.CloseFigure()
        $g.FillPath($fill, $surface)

        # A P with a play-shaped counter and a separate progress mark.
        $letter.AddArc(60,52,32,32,180,90)
        $letter.AddLine(76,52,139,52)
        $letter.AddBezier(139,52,222,52,222,172,139,172)
        $letter.AddLine(139,172,100,172)
        $letter.AddLine(100,172,100,188)
        $letter.AddArc(60,168,40,40,0,180)
        $letter.CloseFigure()
        $letter.StartFigure()
        $letter.AddBezier(102,86,102,81,107,79,112,82)
        $letter.AddLine(112,82,156,107)
        $letter.AddBezier(156,107,162,110,162,114,156,117)
        $letter.AddLine(156,117,112,142)
        $letter.AddBezier(112,142,107,145,102,143,102,138)
        $letter.CloseFigure()
        $g.FillPath([Drawing.Brushes]::White, $letter)
        $accent.AddArc(118,188,20,20,90,180)
        $accent.AddArc(174,188,20,20,270,180)
        $accent.CloseFigure()
        $g.FillPath($mint, $accent)
        $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
        $frames[$size] = $stream.ToArray()
    } finally {
        foreach ($item in $stream,$mint,$fill,$accent,$letter,$surface,$g,$bitmap) { $item.Dispose() }
    }
}
$buffer = [IO.MemoryStream]::new()
$writer = [IO.BinaryWriter]::new($buffer)
try {
    $writer.Write([uint16]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]$sizes.Count)
    $offset = 6 + 16*$sizes.Count
    foreach ($size in $sizes) {
        $writer.Write([byte]($size % 256))
        $writer.Write([byte]($size % 256))
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$frames[$size].Length)
        $writer.Write([uint32]$offset)
        $offset += $frames[$size].Length
    }
    foreach ($size in $sizes) { $writer.Write([byte[]]$frames[$size]) }
    $writer.Flush()
    [IO.File]::WriteAllBytes((Join-Path $icons 'pilidesk.ico'),$buffer.ToArray())
    [IO.File]::WriteAllBytes((Join-Path $icons 'pilidesk.png'),$frames[256])
} finally { $writer.Dispose(); $buffer.Dispose() }
