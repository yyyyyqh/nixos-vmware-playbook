Add-Type -AssemblyName System.Drawing
$dir = "C:\Users\YING2\bin\icons"
$src = [System.Drawing.Bitmap]::new("$dir\official180.png")
$big = New-Object System.Drawing.Bitmap(256, 256, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($big)
$g.Clear([System.Drawing.Color]::Transparent)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$pad = 14
$side = 256 - 2 * $pad
$g.DrawImage($src, $pad, $pad, $side, $side)
$g.Dispose()
$src.Dispose()
$rect = New-Object System.Drawing.Rectangle(0, 0, 256, 256)
$bd = $big.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$len = $bd.Stride * 256
$buf = New-Object byte[] $len
[System.Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $buf, 0, $len)
for ($y = 0; $y -lt 256; $y++) {
  $row = $y * $bd.Stride
  for ($x = 0; $x -lt 256; $x++) {
    $i = $row + $x * 4
    $b = $buf[$i]
    $gg = $buf[$i+1]
    $r = $buf[$i+2]
    $minc = [Math]::Min($r, [Math]::Min($gg, $b))
    if ($minc -ge 250) {
      $buf[$i+3] = 0
    } elseif ($minc -ge 200) {
      $t = (250 - $minc) / 50.0
      $buf[$i+3] = [byte](255 * $t)
      $inv = 250 * (1 - $t)
      $buf[$i] = [byte][Math]::Min(255, [Math]::Max(0, ($b - $inv) / $t))
        $buf[$i+1] = [byte][Math]::Min(255, [Math]::Max(0, ($gg - $inv) / $t))
        $buf[$i+2] = [byte][Math]::Min(255, [Math]::Max(0, ($r - $inv) / $t))
    }
  }
}
[System.Runtime.InteropServices.Marshal]::Copy($buf, 0, $bd.Scan0, $len)
$big.UnlockBits($bd)
$big.Save("$dir\big256.png", [System.Drawing.Imaging.ImageFormat]::Png)
$scaled = @{}
foreach ($s in @(128, 256)) {
  $bm = New-Object System.Drawing.Bitmap($s, $s, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $gg2 = [System.Drawing.Graphics]::FromImage($bm)
  $gg2.Clear([System.Drawing.Color]::Transparent)
  $gg2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $gg2.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $gg2.DrawImage($big, 0, 0, $s, $s)
  $gg2.Dispose()
  $bm.Save("$dir\b_$s.png", [System.Drawing.Imaging.ImageFormat]::Png)
  $bm.Dispose()
  $scaled[$s] = [IO.File]::ReadAllBytes("$dir\b_$s.png")
}
$big.Dispose()
$orig = [IO.File]::ReadAllBytes("$dir\official.ico")
$n = [BitConverter]::ToUInt16($orig, 4)
$entries = @()
for ($i = 0; $i -lt $n; $i++) {
  $o = 6 + 16 * $i
  $w = $orig[$o]
  if ($w -eq 0) { $w = 256 }
  $off = [BitConverter]::ToUInt32($orig, $o + 12)
  $ln = [BitConverter]::ToUInt32($orig, $o + 8)
  $data = New-Object byte[] $ln
  [Array]::Copy($orig, $off, $data, 0, $ln)
  $entries += ,@{ size = [int]$w; data = $data }
}
foreach ($s in @(128, 256)) {
  $entries += ,@{ size = $s; data = $scaled[$s] }
}
$entries = $entries | Sort-Object { -$_.size }
$ms = New-Object IO.MemoryStream
$bw = New-Object IO.BinaryWriter($ms)
$bw.Write([UInt16]0)
$bw.Write([UInt16]1)
$bw.Write([UInt16]$entries.Count)
$offset = 6 + 16 * $entries.Count
foreach ($e in $entries) {
  $dim = if ($e.size -ge 256) { 0 } else { $e.size }
  $bw.Write([byte]$dim)
  $bw.Write([byte]$dim)
  $bw.Write([byte]0)
  $bw.Write([byte]0)
  $bw.Write([UInt16]1)
  $bw.Write([UInt16]32)
  $bw.Write([UInt32]$e.data.Length)
  $bw.Write([UInt32]$offset)
  $offset += $e.data.Length
}
foreach ($e in $entries) { $bw.Write($e.data) }
$bw.Flush()
[IO.File]::WriteAllBytes("$dir\nixos.ico", $ms.ToArray())
$bw.Dispose()
$ms.Dispose()
"entries: " + (($entries | ForEach-Object { $_.size }) -join ', ') + "  size: $((Get-Item "$dir\nixos.ico").Length) bytes"