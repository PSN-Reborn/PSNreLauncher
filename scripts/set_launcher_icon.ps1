$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$image = [Drawing.Image]::FromFile((Resolve-Path 'apps/launcher/assets/psn_reborn_logo.png'))
$bitmap = [Drawing.Bitmap]::new(256, 256)
$graphics = [Drawing.Graphics]::FromImage($bitmap)
$stream = [IO.MemoryStream]::new()
try {
    $graphics.Clear([Drawing.Color]::Transparent)
    $scale = [Math]::Min(256 / $image.Width, 256 / $image.Height)
    $width = [int]($image.Width * $scale)
    $height = [int]($image.Height * $scale)
    $graphics.DrawImage($image, [int]((256 - $width) / 2), [int]((256 - $height) / 2), $width, $height)
    $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
    $png = $stream.ToArray()
    $file = [IO.File]::Create((Join-Path $PWD 'apps/launcher/windows/runner/resources/app_icon.ico'))
    $writer = [IO.BinaryWriter]::new($file)
    try {
        $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]1)
        $writer.Write([byte]0); $writer.Write([byte]0); $writer.Write([byte]0); $writer.Write([byte]0)
        $writer.Write([uint16]1); $writer.Write([uint16]32)
        $writer.Write([uint32]$png.Length); $writer.Write([uint32]22)
        $writer.Write($png)
    } finally { $writer.Dispose() }
} finally { $stream.Dispose(); $graphics.Dispose(); $bitmap.Dispose(); $image.Dispose() }
