#!/bin/zsh
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")" && pwd)"
HUD_BIN="$BASE_DIR/DeepSeekHUD"

if [[ ! -x "$HUD_BIN" ]]; then
  /usr/bin/osascript -e 'display notification "请先在终端运行 ./install.sh 完成编译与初始化" with title "DeepSeek-SnapHUD"'
  exit 1
fi

if [[ $# -ge 1 && -n "${1:-}" && -f "$1" ]]; then
  TMP_IMG="/tmp/deepseek_ocr_cap_$(date +%s)_$$.png"
  cp "$1" "$TMP_IMG"
else
  # Interactive region screenshot (-i: interactive selection, -x: silent)
  TMP_IMG="/tmp/deepseek_ocr_cap_$(date +%s)_$$.png"
  /usr/sbin/screencapture -i -x "$TMP_IMG" || true
  if [[ ! -s "$TMP_IMG" ]]; then
    rm -f "$TMP_IMG"
    exit 0
  fi
fi

# Launch HUD detached in background so Shortcuts finishes immediately
nohup "$HUD_BIN" --delete-after-read "$TMP_IMG" >/tmp/deepseek_hud.log 2>&1 </dev/null &
disown || true
