$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing

$opt = @{
    Dir     = "."
    Format  = "jpeg"
    All     = $false
    Resize  = $false
    Width   = 1200
    Quality = 85
    Help    = $false
}

function Show-Help {
@"
_pic - clipboard image saver / batch image resizer

USAGE
  _pic                          save clipboard image to file
  _pic --all --resize --width=1200
                                resize every image in folder to width 1200

OPTIONS
  --all             process all images found in the folder (instead of clipboard)
  --resize          resize to target width, keep aspect ratio
  --width=N         target width in px (default 1200)
  --dir=PATH        folder to work in (default: current folder, no subfolders)
  --format=FORMAT   output format for clipboard save: jpeg | png (default jpeg)
  --help            show this help

Legacy aliases: -Dir <path>, -Format <jpeg|png>

In --all mode each source file is kept; result is written next to it:
  photo.jpg -> photo_1200.jpg   (or photo_c.jpg when --resize is not used)
  photo.png -> photo_1200.jpg   (PNG is auto-converted to JPEG when resizing)
Images already narrower than --width are still processed (recompressed, not upscaled).
JPEG quality: 85
"@
}

# ---------- arg parsing (manual: we accept both -Dir value and --key=value) ----------
$valueless = @{ '--help' = 1; '-h' = 1; '-?' = 1; '/?' = 1; '--all' = 1; '--resize' = 1; '--ch-size' = 1 }
$valued = @{ '--dir' = 'Dir'; '--folder' = 'Dir'; '-dir' = 'Dir'; '-folder' = 'Dir';
             '--format' = 'Format'; '-format' = 'Format';
             '--width' = 'Width'; '--quality' = 'Quality' }

$i = 0
while ($i -lt $args.Count) {
    $token = $args[$i]
    $name = $token
    $value = $null
    if ($token -match '^([^=]+)=(.*)$') { $name = $Matches[1]; $value = $Matches[2] }
    $key = $name.ToLower()

    if ($valueless.ContainsKey($key)) {
        switch ($key) {
            '--help'  { $opt.Help = $true }
            '--all'   { $opt.All = $true }
            default   { $opt.Resize = $true }
        }
        $i++
        continue
    }

    if ($valued.ContainsKey($key)) {
        $target = $valued[$key]
        if ($null -eq $value) {
            $i++
            if ($i -ge $args.Count) { Write-Error "Missing value for $name"; exit 1 }
            $value = $args[$i]
        }
        if ($target -eq 'Width' -or $target -eq 'Quality') {
            $n = 0
            if (-not [int]::TryParse($value, [ref]$n) -or $n -le 0) {
                Write-Error "Invalid $name value: $value"; exit 1
            }
            $opt[$target] = $n
        } else {
            $opt[$target] = $value
        }
        $i++
        continue
    }

    Write-Error "Unknown option: $token"
    exit 1
}

if ($opt.Help) { Show-Help; exit 0 }

# ---------- batch mode ----------
if ($opt.All) {
    if (-not (Test-Path -LiteralPath $opt.Dir)) { Write-Error "Folder not found: $($opt.Dir)"; exit 1 }

    $exts = @('.jpg', '.jpeg', '.png', '.bmp', '.gif')
    $files = Get-ChildItem -LiteralPath $opt.Dir -File |
             Where-Object { $exts -contains $_.Extension.ToLower() } |
             Sort-Object FullName

    if (-not $files) { Write-Host "No images found in $($opt.Dir)"; exit 0 }

    $jpegCodec = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() |
                 Where-Object { $_.MimeType -eq 'image/jpeg' }

    foreach ($f in $files) {
        $src = $null; $bmp = $null; $g = $null
        try {
            $src = [Drawing.Image]::FromFile($f.FullName)

            # PNG sources are auto-converted to JPEG in resize mode
            $srcExt = $f.Extension.ToLower()
            $convToJpeg = $opt.Resize -and $srcExt -eq '.png'
            $outExt = if ($convToJpeg) { '.jpg' } else { $srcExt }

            if ($opt.Resize) {
                $newW = [Math]::Min($src.Width, $opt.Width)
                $newH = [int][Math]::Round($src.Height * ($newW / $src.Width))
                $isJpeg = $outExt -in @('.jpg', '.jpeg')
                $bmp = if ($isJpeg) {
                    New-Object Drawing.Bitmap($newW, $newH, [Drawing.Imaging.PixelFormat]::Format24bppRgb)
                } else {
                    New-Object Drawing.Bitmap($newW, $newH)
                }
                $g = [Drawing.Graphics]::FromImage($bmp)
                $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::HighQuality
                $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                if ($isJpeg) {
                    $g.Clear([Drawing.Color]::White)
                }
                $g.DrawImage($src, 0, 0, $newW, $newH)
                $g.Dispose(); $g = $null
                $out = Join-Path $f.DirectoryName ($f.BaseName + "_" + $newW + $outExt)
                $img = $bmp
            } else {
                $out = Join-Path $f.DirectoryName ($f.BaseName + "_c" + $outExt)
                $img = $src
            }

            switch ($outExt) {
                '.png' { $img.Save($out, [Drawing.Imaging.ImageFormat]::Png) }
                '.bmp' { $img.Save($out, [Drawing.Imaging.ImageFormat]::Bmp) }
                '.gif' { $img.Save($out, [Drawing.Imaging.ImageFormat]::Gif) }
                default {
                    $ep = New-Object Drawing.Imaging.EncoderParameters(1)
                    $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter([Drawing.Imaging.Encoder]::Quality, [long]$opt.Quality)
                    $img.Save($out, $jpegCodec, $ep)
                    $ep.Dispose()
                }
            }

            $before = $f.Length
            $after = (Get-Item -LiteralPath $out).Length
            Write-Host ("OK   {0} -> {1}  ({2} -> {3} bytes)" -f $f.Name, (Split-Path $out -Leaf), $before, $after)
        }
        catch {
            Write-Warning ("FAIL {0}: {1}" -f $f.FullName, $_.Exception.Message)
        }
        finally {
            if ($g) { $g.Dispose() }
            if ($bmp) { $bmp.Dispose() }
            if ($src) { $src.Dispose() }
        }
    }
    exit 0
}

# ---------- clipboard mode (unchanged) ----------
$data = [Windows.Forms.Clipboard]::GetDataObject()

if (!$data.GetDataPresent([Windows.Forms.DataFormats]::Bitmap)) {
    Write-Error "No bitmap in clipboard"
    exit 1
}

$img = $data.GetData([Windows.Forms.DataFormats]::Bitmap)

$timestamp = Get-Date -Format "yyMMddHHmmss"
$extension = if ($opt.Format -eq "jpeg") { "jpg" } else { "png" }
$file = Join-Path $opt.Dir "clipboard_$timestamp.$extension"

try {
    $imageFormat = if ($opt.Format -eq "jpeg") {
        [Drawing.Imaging.ImageFormat]::Jpeg
    } else {
        [Drawing.Imaging.ImageFormat]::Png
    }

    $img.Save($file, $imageFormat)
    Write-Host $file
}
finally {
    $img.Dispose()
}
