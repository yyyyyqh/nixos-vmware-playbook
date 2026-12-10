Add-Type -AssemblyName System.Drawing
$dir = "C:\Users\YING2\bin\icons"
$svg = Get-Content "$dir\nixos.svg" -Raw
$matches2 = [regex]::Matches($svg, 'points="([^"]+)"')
$polys = @()
foreach ($m in $matches2) {
  $nums = [regex]::Matches($m.Groups[1].Value, '-?\d+(\.\d+)?') | ForEach-Object { [double]$_.Value }
  $pts = @()
  for ($i = 0; $i -lt $nums.Count; $i += 2) { $pts += ,@($nums[$i], $nums[$i+1]) }
  $polys += ,$pts
}
$minX = ($polys | ForEach-Object { $_ } | ForEach-Object { $_[0] } | Measure-Object -Minimum).Minimum
$maxX = ($polys | ForEach-Object { $_ } | ForEach-Object { $_[0] } | Measure-Object -Maximum).Maximum
$minY = ($polys | ForEach-Object { $_ } | ForEach-Object { $_[1] } | Measure-Object -Minimum).Minimum
$maxY = ($polys | ForEach-Object { $_ } | ForEach-Object { $_[1] } | Measure-Object -Maximum).Maximum
$w = $maxX - $minX
$h = $maxY - $minY
$color = [System.Drawing.Color]::FromArgb(255, 82, 119, 195)
$pngs = @{}
foreach ($size in @(16, 24, 32, 48, 64, 128, 256)) {
  $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.Clear([System.Drawing.Color]::Transparent)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $pad = $size * 0.04
  $scale = [Math]::Min(($size - 2*$pad)/$w, ($size - 2*$pad)/$h)
  $offX = ($size - $w*$scale)/2
  $offY = ($size - $h*$scale)/2
  $brush = New-Object System.Drawing.SolidBrush($color)
  foreach ($poly in $polys) {
    $points = @()
    foreach ($p in $poly) {
      $x = $offX + ($p[0] - $minX) * $scale
      $y = $offY + ($p[1] - $minY) * $scale
      $points += New-Object System.Drawing.PointF([float]$x, [float]$y)
    }
    $g.FillPolygon($brush, $points)
  }
  $g.Dispose()
  $path = "$dir\ico_$size.png"
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  $pngs[$size] = [IO.File]::ReadAllBytes($path)
}
$sizes = @(256, 128, 64, 48, 32, 24, 16)
$ms = New-Object IO.MemoryStream
$bw = New-Object IO.BinaryWriter($ms)
$bw.Write([UInt16]0)
$bw.Write([UInt16]1)
$bw.Write([UInt16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
foreach ($s in $sizes) {
  $data = $pngs[$s]
  $dim = if ($s -eq 256) { 0 } else { $s }
  $bw.Write([byte]$dim)
  $bw.Write([byte]$dim)
  $bw.Write([byte]0)
  $bw.Write([byte]0)
  $bw.Write([UInt16]1)
  $bw.Write([UInt16]32)
  $bw.Write([UInt32]$data.Length)
  $bw.Write([UInt32]$offset)
  $offset += $data.Length
}
foreach ($s in $sizes) { $bw.Write($pngs[$s]) }
$bw.Flush()
[IO.File]::WriteAllBytes("$dir\nixos.ico", $ms.ToArray())
$bw.Dispose()
$ms.Dispose()
"ico: $((Get-Item "$dir\nixos.ico").Length) bytes"