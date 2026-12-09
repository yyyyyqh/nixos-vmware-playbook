#!/usr/bin/env bash
# 从宿主机拉剪贴板，写进 Wayland 剪贴板
URL="http://192.168.78.1:8001/"
last=""
while :; do
  v="$(curl -s -m 2 "$URL" 2>/dev/null)"
  if [ -n "$v" ] && [ "$v" != "$last" ]; then
    if printf '%s' "$v" | wl-copy 2>/dev/null; then
      last="$v"
    fi
  fi
  sleep 1
done