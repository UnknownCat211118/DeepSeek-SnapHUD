#!/bin/zsh
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "❌ 本工具仅支持 macOS（依赖 AppKit / WebKit / 快捷指令）。"
  exit 1
fi

BASE_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$BASE_DIR"

echo "=== DeepSeek-SnapHUD (macOS) 一键安装 ==="
echo "安装目录: $BASE_DIR"
echo ""

# 1. Check Swift compiler
if ! command -v swiftc >/dev/null 2>&1; then
  echo "❌ 未检测到 swiftc（Xcode Command Line Tools）。"
  echo "请先在终端执行以下命令安装后再重新运行 ./install.sh："
  echo "  xcode-select --install"
  exit 1
fi

# 2. Compile native macOS HUD binary
echo "[1/3] 正在编译原生 macOS 浮窗程序 (DeepSeekHUD)..."
swiftc -O \
  -framework AppKit \
  -framework WebKit \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  "$BASE_DIR/DeepSeekHUD.swift" -o "$BASE_DIR/DeepSeekHUD"
chmod +x "$BASE_DIR/run.sh" "$BASE_DIR/DeepSeekHUD" "$BASE_DIR/build_shortcut.py"
echo "✓ 编译完成"
echo ""

# 3. Initialize config.json
echo "[2/3] 检查配置文件 config.json..."
if [[ ! -f "$BASE_DIR/config.json" ]]; then
  cp "$BASE_DIR/config.example.json" "$BASE_DIR/config.json"
  chmod 600 "$BASE_DIR/config.json"
fi

CURRENT_KEY="$(/usr/bin/python3 -c 'import json; print(json.load(open("config.json")).get("api_key",""))')"
if [[ -z "$CURRENT_KEY" || "$CURRENT_KEY" == "YOUR_DEEPSEEK_API_KEY" ]]; then
  echo "请输入你的 DeepSeek API Key（去 https://platform.deepseek.com 申请，直接回车则稍后手动填）："
  printf "> "
  read -r USER_KEY || true
  if [[ -n "${USER_KEY:-}" ]]; then
    USER_KEY="$USER_KEY" /usr/bin/python3 - <<'EOF'
import json, os
with open("config.json", "r", encoding="utf-8") as f:
    cfg = json.load(f)
cfg["api_key"] = os.environ["USER_KEY"].strip()
with open("config.json", "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
    f.write("\n")
EOF
    chmod 600 "$BASE_DIR/config.json"
    echo "✓ API Key 已写入 config.json（权限 600，仅本机当前用户可读）"
  else
    echo "⚠️  已跳过，请记得打开 $BASE_DIR/config.json 填入你的 api_key。"
  fi
else
  echo "✓ 已检测到 config.json 中的 API Key"
fi
echo ""

# 4. Generate and sign macOS Shortcut
echo "[3/3] 正在生成并签名专属 macOS 快捷指令..."
if /usr/bin/python3 "$BASE_DIR/build_shortcut.py"; then
  echo "✓ 已生成: $BASE_DIR/DeepSeek-SnapHUD.shortcut"
  echo "正在打开「快捷指令」导入窗口..."
  open "$BASE_DIR/DeepSeek-SnapHUD.shortcut" || true
else
  echo "⚠️  自动签名快捷指令失败（可能未联网或未登录 Apple ID）。"
  echo "你可以 10 秒手动创建："
  echo "  打开「快捷指令」App → 新建 → 添加「运行 Shell 脚本」→ 填入："
  echo "  \"$BASE_DIR/run.sh\""
fi

echo ""
echo "=========================================="
echo "✅ 安装完成！最后只需在「快捷指令」里做 2 件事："
echo "1. 顶部菜单「快捷指令 → 设置 → 高级」勾选【允许运行脚本】"
echo "2. 打开导入的 DeepSeek-SnapHUD → 右上角 ⓘ → 点【添加键盘快捷键】（如 ⌥⇧S）"
echo "3. 首次截屏若弹出 com.apple.WorkflowKit.MacHelper 录屏权限请求，点【允许】"
echo "=========================================="
