$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$dir = Join-Path $env:TEMP ("_pic_check_" + [Guid]::NewGuid().ToString('N').Substring(0,8))
New-Item -ItemType Directory -Path $dir | Out-Null

try {
    # PNG 1600x900 with alpha
    $bmp = New-Object Drawing.Bitmap(1600, 900, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.Clear([Drawing.Color]::Transparent)
    $g.FillRectangle((New-Object Drawing.SolidBrush([Drawing.Color]::Red)), 0, 0, 800, 900)
    $g.Dispose()
    $png = Join-Path $dir 'shot.png'
    $bmp.Save($png, [Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()

    # JPG 1600x900
    $b2 = New-Object Drawing.Bitmap(1600, 900, [Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $g2 = [Drawing.Graphics]::FromImage($b2)
    $g2.Clear([Drawing.Color]::Blue)
    $g2.Dispose()
    $jpg = Join-Path $dir 'plain.jpg'
    $b2.Save($jpg, [Drawing.Imaging.ImageFormat]::Jpeg)
    $b2.Dispose()

    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot '_pic.ps1') --all --resize --width=1200 --dir=$dir
    if ($LASTEXITCODE -ne 0) { throw "script exited $LASTEXITCODE" }

    $out = Get-ChildItem -LiteralPath $dir -File | Sort-Object Name
    $out | Format-Table Name, Length -AutoSize | Out-String | Write-Host

    $pngOut = Join-Path $dir 'shot_1200.jpg'
    $jpgOut = Join-Path $dir 'plain_1200.jpg'
    if (-not (Test-Path $pngOut)) { throw "PNG was not converted to JPG: $pngOut missing" }
    if (Test-Path (Join-Path $dir 'shot_1200.png')) { throw "PNG output still produced" }
    if (-not (Test-Path $jpgOut)) { throw "JPEG source not processed: $jpgOut missing" }

    # converted PNG must be a real JPEG
    $img = [Drawing.Image]::FromFile($pngOut)
    $w = $img.Width; $fmt = $img.RawFormat.Guid
    $img.Dispose()
    if ($w -ne 1200) { throw "expected width 1200, got $w" }
    if ($fmt -ne [Drawing.Imaging.ImageFormat]::Jpeg.Guid) { throw "output is not JPEG" }

    # transparency must have been flattened to white, not black
    $chk = New-Object Drawing.Bitmap($pngOut)
    $c = $chk.GetPixel(1100, 450)   # transparent area of the source (right half)
    $chk.Dispose()
    if ($c.R -ne 255 -or $c.G -ne 255 -or $c.B -ne 255) { throw "transparent area is ($($c.R),$($c.G),$($c.B)), expected white" }

    # originals untouched
    if (-not (Test-Path $png)) { throw "original PNG was removed" }
    if (-not (Test-Path $jpg)) { throw "original JPG was removed" }

    Write-Host "PASS: png -> jpg conversion ok (w=$w, alpha flattened to white)" -ForegroundColor Green
}
finally {
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
}
