Add-Type -AssemblyName System.Windows.Forms
$ip = [System.Net.IPAddress]::Parse('192.168.78.1')
$l = New-Object System.Net.Sockets.TcpListener($ip, 8001)
$l.Start()
while ($true) {
  try {
    $c = $l.AcceptTcpClient()
    $s = $c.GetStream()
    $s.ReadTimeout = 1500
    $buf = New-Object byte[] 2048
    try { [void]$s.Read($buf, 0, 2048) } catch {}
    $txt = ''
    try { $txt = [System.Windows.Forms.Clipboard]::GetText() } catch { $txt = '' }
    if ($null -eq $txt) { $txt = '' }
    $bytes = [Text.Encoding]::UTF8.GetBytes([string]$txt)
    $hdr = "HTTP/1.1 200 OK`r`nContent-Type: text/plain; charset=utf-8`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`n`r`n"
    $hb = [Text.Encoding]::ASCII.GetBytes($hdr)
    $s.Write($hb, 0, $hb.Length)
    $s.Write($bytes, 0, $bytes.Length)
    $s.Flush()
    $c.Close()
  } catch { }
}