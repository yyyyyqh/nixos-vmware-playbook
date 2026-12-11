#!/usr/bin/env bash
# 检查目录下所有 ELF 文件在 nix-ld 库环境下还缺哪些共享库
# 用法: bash check-missing-libs.sh [目录]
# 默认检查豆包 CLI 安装目录
set -u
target="${1:-$HOME/.local/share/doubao_cli/app/current}"
nixld="/run/current-system/sw/share/nix-ld/lib"
if [ ! -d "$nixld" ]; then
  echo "找不到 $nixld，先在 configuration.nix 里开 programs.nix-ld.enable = true" >&2
  exit 1
fi
export LD_LIBRARY_PATH="$nixld:$target${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
found=0
while IFS= read -r -d '' f; do
  magic=$(head -c 4 "$f" 2>/dev/null | od -An -tx1 | tr -d ' \n')
  [ "$magic" = "7f454c46" ] || continue
  missing=$(ldd "$f" 2>/dev/null | grep "not found" | awk '{print $1}' | sort -u)
  if [ -n "$missing" ]; then
    found=1
    echo "$f"
    printf '%s\n' "$missing" | sed 's/^/    /'
  fi
done < <(find "$target" -maxdepth 2 -type f -print0 2>/dev/null)
if [ "$found" -eq 0 ]; then
  echo "没有缺失的库"
fi