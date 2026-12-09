$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function RevBits([byte]$b) {
    $r = 0
    for ($i = 0; $i -lt 8; $i++) { if ($b -band (1 -shl $i)) { $r = $r -bor (1 -shl (7 - $i)) } }
    return [byte]$r
}

function VncConnect2([string]$pass, [string]$host_ = '127.0.0.1', [int]$port = 5900) {
    $c = New-Object Net.Sockets.TcpClient
    $c.NoDelay = $true
    $c.ReceiveTimeout = 8000
    $c.SendTimeout = 8000
    $c.Connect($host_, $port)
    $s = $c.GetStream()
    $r = New-Object IO.BinaryReader($s)
    [void]$s.Read((New-Object byte[] 12), 0, 12)
    $out = [Text.Encoding]::ASCII.GetBytes("RFB 003.008`n")
    $s.Write($out, 0, $out.Length); $s.Flush()
    $n = $r.ReadByte()
    $types = $r.ReadBytes($n)
    if ($types -notcontains 2) { throw "no VncAuth offered" }
    $s.Write([byte[]]@(2), 0, 1); $s.Flush()
    $challenge = $r.ReadBytes(16)
    $key = New-Object byte[] 8
    $pb = [Text.Encoding]::ASCII.GetBytes($pass)
    for ($i = 0; $i -lt 8; $i++) { $key[$i] = if ($i -lt $pb.Length) { RevBits $pb[$i] } else { 0 } }
    $des = [System.Security.Cryptography.DES]::Create()
    $des.Mode = [System.Security.Cryptography.CipherMode]::ECB
    $des.Padding = [System.Security.Cryptography.PaddingMode]::None
    $des.Key = $key
    $enc = $des.CreateEncryptor()
    $resp = $enc.TransformFinalBlock($challenge, 0, 16)
    $s.Write($resp, 0, 16); $s.Flush()
    $status = $r.ReadUInt32()
    if ($status -ne 0) { throw "vnc auth failed: $status" }
    $s.Write([byte[]]@(1), 0, 1); $s.Flush()
    $w = ([int]$r.ReadByte() -shl 8) -bor [int]$r.ReadByte()
    $h = ([int]$r.ReadByte() -shl 8) -bor [int]$r.ReadByte()
    $pf = $r.ReadBytes(16)
    $nl = ([int]$r.ReadByte() -shl 24) -bor ([int]$r.ReadByte() -shl 16) -bor ([int]$r.ReadByte() -shl 8) -bor [int]$r.ReadByte()
    $name = [Text.Encoding]::ASCII.GetString($r.ReadBytes($nl))
    return @{ Client = $c; Stream = $s; Reader = $r; Width = $w; Height = $h; Name = $name }
}

function VncKey2($v, [int[]]$keysyms) {
    $ms = New-Object IO.MemoryStream
    foreach ($k in $keysyms) {
        foreach ($down in 1, 0) {
            $ms.WriteByte(4); $ms.WriteByte([byte]$down); $ms.WriteByte(0); $ms.WriteByte(0)
            $ms.WriteByte([byte](($k -shr 24) -band 0xFF)); $ms.WriteByte([byte](($k -shr 16) -band 0xFF))
            $ms.WriteByte([byte](($k -shr 8) -band 0xFF)); $ms.WriteByte([byte]($k -band 0xFF))
        }
    }
    $arr = $ms.ToArray(); $v.Stream.Write($arr, 0, $arr.Length); $v.Stream.Flush()
}

function VncType2($v, [string]$text) {
    $keys = @()
    foreach ($ch in $text.ToCharArray()) {
        if ($ch -eq "`n") { $keys += 0xFF0D }
        elseif ($ch -eq "`t") { $keys += 0xFF09 }
        else { $keys += [int][char]$ch }
    }
    VncKey2 $v $keys
}

function VncPointer($v, [int]$x, [int]$y, [int]$mask = 0) {
    $b = [byte[]]@(5, [byte]$mask, [byte](($x -shr 8) -band 0xFF), [byte]($x -band 0xFF), [byte](($y -shr 8) -band 0xFF), [byte]($y -band 0xFF))
    $v.Stream.Write($b, 0, 6); $v.Stream.Flush()
}

function VncGrab2($v, [string]$path) {
    $w = $v.Width; $h = $v.Height
    # SetPixelFormat 32bpp
    $ms = New-Object IO.MemoryStream
    foreach ($b in 0,0,0,0,32,24,0,1,0,255,0,255,0,255,16,8,0,0,0,0) { $ms.WriteByte([byte]$b) }
    $arr = $ms.ToArray(); $v.Stream.Write($arr, 0, $arr.Length); $v.Stream.Flush()
    $req = [byte[]]@(3,0,0,0,0,0,0,0,0,0)
    $req[6] = [byte](($w -shr 8) -band 0xFF); $req[7] = [byte]($w -band 0xFF)
    $req[8] = [byte](($h -shr 8) -band 0xFF); $req[9] = [byte]($h -band 0xFF)
    $v.Stream.Write($req, 0, 10); $v.Stream.Flush()
    while ($true) {
        $type = $v.Reader.ReadByte()
        if ($type -eq 0) { break }
        if ($type -eq 2) { throw "server requested bell" }
        if ($type -eq 1) {
            $n = ([int]$v.Reader.ReadByte() -shl 8) -bor [int]$v.Reader.ReadByte()
            for ($i = 0; $i -lt $n; $i++) { [void]$v.Reader.ReadByte(); [void]$v.Reader.ReadBytes(3) }
            continue
        }
    }
    [void]$v.Reader.ReadByte()
    $nrect = ([int]$v.Reader.ReadByte() -shl 8) -bor [int]$v.Reader.ReadByte()
    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppRgb)
    $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppRgb)
    try {
        for ($i = 0; $i -lt $nrect; $i++) {
            $x = ([int]$v.Reader.ReadByte() -shl 8) -bor [int]$v.Reader.ReadByte()
            $y = ([int]$v.Reader.ReadByte() -shl 8) -bor [int]$v.Reader.ReadByte()
            $rw = ([int]$v.Reader.ReadByte() -shl 8) -bor [int]$v.Reader.ReadByte()
            $rh = ([int]$v.Reader.ReadByte() -shl 8) -bor [int]$v.Reader.ReadByte()
            $encType = $v.Reader.ReadInt32()
            if ($encType -ne 0) { throw "unsupported encoding $encType" }
            $bytes = $v.Reader.ReadBytes($rw * $rh * 4)
            for ($row = 0; $row -lt $rh; $row++) {
                $dst = [IntPtr]($data.Scan0.ToInt64() + (($y + $row) * $data.Stride) + ($x * 4))
                [System.Runtime.InteropServices.Marshal]::Copy($bytes, $row * $rw * 4, $dst, $rw * 4)
            }
        }
    } finally { $bmp.UnlockBits($data) }
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}
$script:ShiftMap = @{
  '~'='`'; '!'='1'; '@'='2'; '#'='3'; '$'='4'; '%'='5'; '^'='6'; '&'='7'; '*'='8'; '('='9'; ')'='0'
  '_'='-'; '+'='='; '{'='['; '}'=']'; '|'='\'; ':'=';'; '"'="'"; '<'=','; '>'='.'; '?'='/'
}

function VncType3($v, [string]$text) {
    foreach ($ch in $text.ToCharArray()) {
        $shift = $false
        $base = $ch
        if ($ch -cmatch '[A-Z]') { $shift = $true; $base = $ch.ToString().ToLower() }
        elseif ($script:ShiftMap.ContainsKey([string]$ch)) { $shift = $true; $base = $script:ShiftMap[[string]$ch] }
        if ($ch -eq "`n") { VncKey2 $v @(0xFF0D); continue }
        if ($shift) { VncKey2 $v @(0xFFE1) }
        $code = [int][char]$base
        $ms = New-Object IO.MemoryStream
        foreach ($down in 1,0) {
            $ms.WriteByte(4); $ms.WriteByte([byte]$down); $ms.WriteByte(0); $ms.WriteByte(0)
            $ms.WriteByte([byte](($code -shr 24) -band 0xFF)); $ms.WriteByte([byte](($code -shr 16) -band 0xFF))
            $ms.WriteByte([byte](($code -shr 8) -band 0xFF)); $ms.WriteByte([byte]($code -band 0xFF))
        }
        $arr = $ms.ToArray(); $v.Stream.Write($arr,0,$arr.Length); $v.Stream.Flush()
    }
}

function VncBackspace($v, [int]$n) {
    for ($i=0; $i -lt $n; $i++) { VncKey2 $v @(0xFF08) }
}

function VncCombo($v, [int[]]$keys) {
    $ms = New-Object IO.MemoryStream
    foreach ($k in $keys) {
        $ms.WriteByte(4); $ms.WriteByte(1); $ms.WriteByte(0); $ms.WriteByte(0)
        $ms.WriteByte([byte](($k -shr 24) -band 0xFF)); $ms.WriteByte([byte](($k -shr 16) -band 0xFF))
        $ms.WriteByte([byte](($k -shr 8) -band 0xFF)); $ms.WriteByte([byte]($k -band 0xFF))
    }
    $rev = $keys.Clone(); [array]::Reverse($rev)
    foreach ($k in $rev) {
        $ms.WriteByte(4); $ms.WriteByte(0); $ms.WriteByte(0); $ms.WriteByte(0)
        $ms.WriteByte([byte](($k -shr 24) -band 0xFF)); $ms.WriteByte([byte](($k -shr 16) -band 0xFF))
        $ms.WriteByte([byte](($k -shr 8) -band 0xFF)); $ms.WriteByte([byte]($k -band 0xFF))
    }
    $arr = $ms.ToArray(); $v.Stream.Write($arr,0,$arr.Length); $v.Stream.Flush()
}

function VncType4($v, [string]$text) {
    foreach ($ch in $text.ToCharArray()) {
        if ($ch -eq "`n") { VncCombo $v @(0xFF0D); continue }
        $shift = $false; $base = $ch
        if ($ch -cmatch '[A-Z]') { $shift = $true; $base = $ch.ToString().ToLower() }
        elseif ($script:ShiftMap.ContainsKey([string]$ch)) { $shift = $true; $base = $script:ShiftMap[[string]$ch] }
        $code = [int][char]$base
        if ($shift) { VncCombo $v @(0xFFE1, $code) } else { VncCombo $v @($code) }
        Start-Sleep -Milliseconds 12
    }
}

function VncType5($v, [string]$text, [int]$delay = 40) {
    foreach ($ch in $text.ToCharArray()) {
        if ($ch -eq "`n") { VncCombo $v @(0xFF0D); Start-Sleep -Milliseconds $delay; continue }
        $shift = $false; $base = $ch
        if ($ch -cmatch '[A-Z]') { $shift = $true; $base = $ch.ToString().ToLower() }
        elseif ($script:ShiftMap.ContainsKey([string]$ch)) { $shift = $true; $base = $script:ShiftMap[[string]$ch] }
        $code = [int][char]$base
        if ($shift) { VncCombo $v @(0xFFE1, $code) } else { VncCombo $v @($code) }
        Start-Sleep -Milliseconds $delay
    }
}

function VncTypeSafe($v, [string]$text) {
    $chunks = [regex]::Matches($text, '.{1,12}') | ForEach-Object { $_.Value }
    foreach ($c in $chunks) {
        VncType5 $v $c 110
        Start-Sleep -Milliseconds 350
    }
}
