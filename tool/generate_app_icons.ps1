# Generate platform icon sizes from the supplied logo without stretching or
# cropping it. Run from any directory; requires Windows System.Drawing.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$projectRoot = Split-Path -Parent $PSScriptRoot
$sourcePath = Join-Path $projectRoot 'assets/branding/logo.png'
$source = [System.Drawing.Image]::FromFile($sourcePath)
function Write-Icon([string]$RelativePath, [int]$Size) {
    $bitmap = [System.Drawing.Bitmap]::new($Size, $Size)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.Clear([System.Drawing.Color]::FromArgb(37, 45, 51))
        $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $ratio = [Math]::Min($Size / $source.Width, $Size / $source.Height)
        $width = [int][Math]::Round($source.Width * $ratio)
        $height = [int][Math]::Round($source.Height * $ratio)
        $rect = [System.Drawing.Rectangle]::new([int](($Size - $width) / 2), [int](($Size - $height) / 2), $width, $height)
        $graphics.DrawImage($source, $rect)
        $bitmap.Save((Join-Path $projectRoot $RelativePath), [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $graphics.Dispose()
        $bitmap.Dispose()
    }
}
try {
    $androidSizes = @{mdpi=48; hdpi=72; xhdpi=96; xxhdpi=144; xxxhdpi=192}
    foreach ($density in $androidSizes.Keys) {
        Write-Icon "android/app/src/main/res/mipmap-$density/ic_launcher.png" $androidSizes[$density]
    }
    $catalog = 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    $manifest = Get-Content -LiteralPath (Join-Path $projectRoot "$catalog/Contents.json") -Raw | ConvertFrom-Json
    foreach ($entry in $manifest.images) {
        $points = [double]::Parse($entry.size.Split('x')[0], [Globalization.CultureInfo]::InvariantCulture)
        $scale = [int]$entry.scale.TrimEnd('x')
        Write-Icon "$catalog/$($entry.filename)" ([int]($points * $scale))
    }
} finally {
    $source.Dispose()
}
Write-Output 'Generated Android and iOS app icons.'
