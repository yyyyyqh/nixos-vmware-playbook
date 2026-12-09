#!/usr/bin/env bash
cd ~
for i in $(seq 1 20); do
  rm -rf /tmp/org.chromium.Chromium.scoped_dir.* /tmp/login.log
  doubao login --qr=png > /tmp/login.log 2>&1 &
  LP=$!
  for t in $(seq 1 10); do
    sleep 2
    P=$(grep -o "/tmp/[^ ]*qrcode.png" /tmp/login.log 2>/dev/null | head -1)
    if [ -n "$P" ] && [ -f "$P" ]; then cp "$P" ~/qr_latest.png 2>/dev/null; break; fi
  done
  echo "[$(date +%H:%M:%S)] round $i QR ready" >> /tmp/qrloop.log
  wait $LP
  if grep -q "????\|???\|success" /tmp/login.log; then echo "LOGIN_OK" >> /tmp/qrloop.log; break; fi
  sleep 1
done
echo LOOP_END >> /tmp/qrloop.log
