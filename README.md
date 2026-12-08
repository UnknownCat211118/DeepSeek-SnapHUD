# DeepSeek-SnapHUD (macOS)

> **⚠️ 仅支持 macOS（macOS 14 及以上，兼容 Apple Silicon 与 Intel）**，不支持 Windows / Linux。

一个极简、超轻量的 macOS 原生截屏识图浮窗工具。按下全局快捷键框选屏幕任意区域，直接将图片发送给 **DeepSeek 视觉推理模型（默认 `deepseek-flash` / DeepSeek-V4.1-Flash，`high` 档思考）**，答案以**全透明迷你文字浮窗**贴角显示，并自动写入剪贴板。

---

## 核心特点

- **纯原生零常驻**：Swift + AppKit + WKWebView 原生编译（体积 < 200KB），用完即退，不占后台内存，不出现在 Dock 栏。
- **一步视觉推理**：直接把截图传给支持多模态的 `deepseek-flash`（也支持在配置中替换为任意 OpenAI 兼容视觉模型 API），默认开启 `reasoning_effort: "high"` 深度思考并流式输出。
- **极简全透明浮窗**：无背景底色、无边框阴影、默认贴屏幕右上角仅留清晰小字；支持在全屏应用上方置顶，鼠标悬停顶部才浮现拖动区与复制/关闭按钮。
- **离线数学公式渲染**：内置离线 KaTeX + Marked，数学公式、分数、上下标、代码片段秒级渲染，不依赖外网 CDN。
- **自动复制 + 单实例防堆积**：出结果瞬间自动写入剪贴板；连续截新图自动替换旧浮窗；框选时按 `Esc` 取消截屏直接退出，不消耗 API 额度。

---

## 安装前准备

1. **系统**：macOS 14 或更高版本。
2. **DeepSeek API Key**：前往 [DeepSeek 开放平台](https://platform.deepseek.com) 申请一个自己的 API Key（或任意兼容 OpenAI Vision 格式的中转 API）。
3. **Swift 命令行工具**：如未安装，在终端运行一次：
   ```bash
   xcode-select --install
   ```

---

## 3 步快速安装

### 第 1 步：下载并放到固定目录

将本项目下载（`git clone` 或解压 ZIP）后，放到一个**不会再随便移动**的目录（例如 `~/Applications/DeepSeek-SnapHUD` 或 `~/DeepSeek-SnapHUD`）。

> 注意：快捷指令会绑定当前目录的 `run.sh` 路径，如果以后移动了文件夹，重新跑一次 `./install.sh` 即可。

### 第 2 步：运行一键安装脚本

打开「终端（Terminal）」，进入该文件夹并运行：

```bash
cd /你的路径/DeepSeek-SnapHUD
chmod +x install.sh
./install.sh
```

脚本会自动完成以下 3 件事：
1. 使用系统 `swiftc` 为你的 Mac 编译原生可执行文件 `DeepSeekHUD`；
2. 从模板生成私有配置文件 `config.json`（权限自动设为 `600`），并提示你粘贴自己的 DeepSeek API Key；
3. 按你的本机路径自动生成并签名专属快捷指令 `DeepSeek-SnapHUD.shortcut`，并弹出「快捷指令」导入窗口——点 **「添加快捷指令」** 即可。

### 第 3 步：在「快捷指令」中开启权限并绑定快捷键（只需设一次）

1. **允许运行脚本**：
   打开 macOS 自带的 **「快捷指令（Shortcuts）」** App → 顶部菜单栏点 **`快捷指令 → 设置 → 高级`** → 勾选 **「允许运行脚本」**。
2. **绑定全局快捷键**：
   在「快捷指令」里双击打开刚导入的 **DeepSeek-SnapHUD** → 点击右上角 **`ⓘ`**（快捷指令详情）→ 点 **「添加键盘快捷键」**（例如 `⌥⇧S` 或 `⌘⇧1`）。
3. **首次截屏授权**：
   第一次按下快捷键截屏时，macOS 可能会弹出 `com.apple.WorkflowKit.MacHelper`（苹果官方快捷指令后台组件）的「屏幕录制」授权确认，点 **「允许」** 即可，之后不再弹出。

---

## 日常使用

| 操作 | 说明 |
| :--- | :--- |
| **按下你绑定的快捷键** | 鼠标变成静音十字准星，框选屏幕任意区域松手即开始识图推理 |
| **框选时按 `Esc`** | 取消本次截屏，直接退出，不发起 API 请求 |
| **浮窗出现后按 `Esc` / `⌘W`** | 立即关闭浮窗 |
| **鼠标移到浮窗顶部** | 显示隐藏控制条：按住可拖动位置，点击「复制」或「✕」关闭 |
| **自动复制** | 答案生成完毕自动写入系统剪贴板，直接 `⌘V` 粘贴即可 |

---

## 自定义配置（`config.json`）

运行过 `./install.sh` 后，打开目录里的 `config.json` 即可随时微调参数（**改完立刻生效，无需重新编译**）：

```json
{
  "api_key": "sk-你的真实Key",
  "base_url": "https://api.deepseek.com",
  "model": "deepseek-flash",
  "reasoning_effort": "high",
  "max_image_dimension": 1920,
  "jpeg_quality": 0.88,
  "auto_copy": true,
  "window_width": 150,
  "window_height": 72,
  "window_opacity": 0.75,
  "window_position": "top-right",
  "font_size": 10,
  "system_prompt": "..."
}
```

| 字段 | 说明 | 可选值 / 示例 |
| :--- | :--- | :--- |
| `api_key` | 你的 API Key（**切勿提交到公开仓库**） | `sk-...` |
| `base_url` | 接口地址（支持任意 OpenAI 兼容视觉接口） | 默认 `https://api.deepseek.com` |
| `model` | 视觉模型 ID | 默认 `deepseek-flash` |
| `reasoning_effort` | 思考深度档位 | `low` / `high` / `max` |
| `window_width` / `window_height` | 浮窗默认宽高（像素） | 默认 `150` / `72`（想要大窗口可改 `420` / `360`） |
| `window_opacity` | 文字整体透明度 | `0.1` ～ `1.0`（默认 `0.75`） |
| `window_position` | 默认弹出角落 | `top-right` / `top-left` / `bottom-left` / `bottom-right` |
| `font_size` | 正文字号（像素） | 默认 `10`（正常阅读可改 `13` 或 `14`） |
| `auto_copy` | 完成后是否自动写入剪贴板 | `true` / `false` |
| `system_prompt` | 系统提示词（默认极简直出答案、无标题废话） | 可按需改成带解析模式或翻译模式 |

---

## 常见问题排查

1. **提示找不到 `swiftc`？**
   在终端执行 `xcode-select --install`，等安装完成后再运行 `./install.sh`。
2. **按下快捷键没反应或提示脚本权限被拒？**
   检查「快捷指令」App 的 `设置 → 高级 → 允许运行脚本` 是否已勾选。
3. **截屏只截到壁纸、识别不到浏览器/软件内容？**
   打开 `系统设置 → 隐私与安全性 → 录屏与系统录音`，确保「快捷指令」或 `com.apple.WorkflowKit.MacHelper` 已开启权限。
4. **如何查看详细报错日志？**
   在终端运行 `cat /tmp/deepseek_hud.log` 即可查看最近的 API 调用耗时和错误信息。
5. **想改完 `DeepSeekHUD.swift` 源码后重新编译？**
   直接再跑一遍 `./install.sh` 即可，已有 `config.json` 不会被覆盖。

---

## 项目结构

```text
DeepSeek-SnapHUD/
├── install.sh           # 一键编译 + 初始化配置 + 生成签名快捷指令
├── build_shortcut.py    # 自动生成并签名本机专属 .shortcut
├── run.sh               # 静音框选截屏并后台唤起浮窗
├── DeepSeekHUD.swift    # macOS 原生浮窗与流式 API 核心源码
├── ui.html              # 全透明浮窗前端（支持离线 KaTeX 公式渲染）
├── config.example.json  # 配置模板（不含任何密钥）
├── assets/              # 离线 KaTeX 与 Marked 前端资源
└── LICENSE              # MIT 协议
```

## License

MIT
