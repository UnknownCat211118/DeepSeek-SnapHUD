import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WebKit

// MARK: - Config

struct AppConfig: Codable {
    let api_key: String
    let base_url: String
    let model: String
    let reasoning_effort: String
    let max_image_dimension: Int
    let jpeg_quality: Double
    let auto_copy: Bool
    let window_width: Double?
    let window_height: Double?
    let window_opacity: Double?
    let window_position: String?
    let font_size: Double?
    let system_prompt: String
}

// MARK: - Custom Floating Panel

final class FloatingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            NSApp.terminate(nil)
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - Main Controller

@MainActor
final class HUDController: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private var panel: FloatingHUDPanel!
    private var webView: WKWebView!
    private let imagePath: String
    private let deleteAfterRead: Bool
    private let baseDir: URL
    private var config: AppConfig?
    private var hasStartedPipeline = false
    private var pipelineTask: Task<Void, Never>?

    init(imagePath: String, deleteAfterRead: Bool, baseDir: URL) {
        self.imagePath = imagePath
        self.deleteAfterRead = deleteAfterRead
        self.baseDir = baseDir
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadConfig()
        setupMainMenu()
        setupPanel()
        loadUI()
    }

    func applicationWillTerminate(_ notification: Notification) {
        pipelineTask?.cancel()
        cleanupPidIfSelf()
    }

    private func loadConfig() {
        let configURL = baseDir.appendingPathComponent("config.json")
        if let data = try? Data(contentsOf: configURL) {
            config = try? JSONDecoder().decode(AppConfig.self, from: data)
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭", action: #selector(closeFromMenu), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func closeFromMenu() {
        NSApp.terminate(nil)
    }

    private func setupPanel() {
        let width: CGFloat = CGFloat(config?.window_width ?? 150)
        let height: CGFloat = CGFloat(config?.window_height ?? 72)
        let opacity: CGFloat = CGFloat(config?.window_opacity ?? 0.75)

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pad: CGFloat = 6
        let pos = config?.window_position ?? "top-right"
        let originX: CGFloat
        let originY: CGFloat
        switch pos {
        case "top-left":
            originX = visible.minX + pad
            originY = visible.maxY - height - pad
        case "bottom-left":
            originX = visible.minX + pad
            originY = visible.minY + pad
        case "bottom-right":
            originX = visible.maxX - width - pad
            originY = visible.minY + pad
        default: // top-right
            originX = visible.maxX - width - pad
            originY = visible.maxY - height - pad
        }
        let rect = NSRect(x: originX, y: originY, width: width, height: height)

        panel = FloatingHUDPanel(
            contentRect: rect,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )

        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 90, height: 42)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.alphaValue = opacity

        let webConfig = WKWebViewConfiguration()
        webConfig.userContentController.add(self, name: "hud")
        webConfig.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")

        webView = WKWebView(frame: panel.contentView!.bounds, configuration: webConfig)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")

        panel.contentView?.addSubview(webView)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func loadUI() {
        let htmlURL = baseDir.appendingPathComponent("ui.html")
        webView.loadFileURL(htmlURL, allowingReadAccessTo: baseDir)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fputs("[DeepSeekHUD] WebView didFail: \(error.localizedDescription)\n", stderr)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fputs("[DeepSeekHUD] WebView didFailProvisionalNavigation: \(error.localizedDescription)\n", stderr)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !hasStartedPipeline else { return }
        hasStartedPipeline = true

        guard let cfg = config else {
            pushUI(["phase": "error", "error": "找不到 config.json，请先运行 ./install.sh"])
            return
        }

        if let fs = cfg.font_size {
            webView.evaluateJavaScript("window.hudSetStyle(\(fs));", completionHandler: nil)
        }

        let trimmedKey = cfg.api_key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedKey.isEmpty || trimmedKey == "YOUR_DEEPSEEK_API_KEY" {
            pushUI(["phase": "error", "error": "请先在 config.json 填入你的 DeepSeek API Key"])
            return
        }

        pipelineTask = Task { [weak self] in
            await self?.runPipeline(config: cfg)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }

        switch action {
        case "close":
            NSApp.terminate(nil)
        case "copy":
            if let text = body["text"] as? String {
                copyToClipboard(text)
            }
        case "togglePin":
            let pinned = (body["pinned"] as? Bool) ?? true
            panel.level = pinned ? .floating : .normal
            panel.isFloatingPanel = pinned
        case "startDrag":
            if let event = NSApp.currentEvent {
                panel.performDrag(with: event)
            }
        default:
            break
        }
    }

    private func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    private func pushUI(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
              var json = String(data: data, encoding: .utf8) else { return }
        json = json
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        webView.evaluateJavaScript("window.hudUpdate(\(json));", completionHandler: nil)
    }

    // MARK: - Image Preparation

    nonisolated private static func prepareImageBase64(path: String, maxDim: Int, quality: Double) throws -> (base64: String, mime: String) {
        let url = URL(fileURLWithPath: path)
        let rawData = try Data(contentsOf: url)
        guard !rawData.isEmpty else {
            throw NSError(domain: "DeepSeekHUD", code: 1, userInfo: [NSLocalizedDescriptionKey: "截图文件为空"])
        }

        guard let source = CGImageSourceCreateWithData(rawData as CFData, nil) else {
            return (rawData.base64EncodedString(), "image/png")
        }

        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let height = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        let longest = max(width, height)

        let cgImage: CGImage?
        if longest > maxDim && maxDim > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDim
            ]
            cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        } else {
            cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }

        guard let image = cgImage else {
            return (rawData.base64EncodedString(), "image/png")
        }

        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return (rawData.base64EncodedString(), "image/png")
        }
        let destOpts: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(dest, image, destOpts as CFDictionary)
        if CGImageDestinationFinalize(dest) {
            return ((outData as Data).base64EncodedString(), "image/jpeg")
        }
        return (rawData.base64EncodedString(), "image/png")
    }

    // MARK: - DeepSeek Vision + Thinking Stream

    private func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 300
        cfg.timeoutIntervalForResource = 600
        return URLSession(configuration: cfg)
    }

    private func streamDeepSeek(
        session: URLSession,
        config: AppConfig,
        body: [String: Any],
        onDelta: @escaping @MainActor (_ reasoning: String, _ content: String) -> Void
    ) async throws -> (reasoning: String, content: String) {
        let endpoint = config.base_url.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/chat/completions"
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "DeepSeekHUD", code: 2, userInfo: [NSLocalizedDescriptionKey: "无效的 base_url"])
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(config.api_key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (bytes, response) = try await session.bytes(for: req)
        guard let httpResp = response as? HTTPURLResponse else {
            throw NSError(domain: "DeepSeekHUD", code: 3, userInfo: [NSLocalizedDescriptionKey: "无有效响应"])
        }

        if httpResp.statusCode != 200 {
            var errBytes = Data()
            for try await b in bytes {
                errBytes.append(b)
                if errBytes.count > 4096 { break }
            }
            let errText = String(data: errBytes, encoding: .utf8) ?? ""
            var msg = "HTTP \(httpResp.statusCode)"
            if let obj = try? JSONSerialization.jsonObject(with: errBytes) as? [String: Any],
               let errObj = obj["error"] as? [String: Any],
               let detail = errObj["message"] as? String {
                msg += ": \(detail)"
            } else if !errText.isEmpty {
                msg += ": \(errText)"
            }
            throw NSError(domain: "DeepSeekHUD", code: httpResp.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        var totalReasoning = ""
        var totalContent = ""
        var lastPush = Date.distantPast

        for try await line in bytes.lines {
            if Task.isCancelled { break }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("data:") else { continue }
            let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }

            guard let jsonData = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any] else { continue }

            var changed = false
            if let r = delta["reasoning_content"] as? String, !r.isEmpty {
                totalReasoning += r
                changed = true
            }
            if let c = delta["content"] as? String, !c.isEmpty {
                totalContent += c
                changed = true
            }

            if changed {
                let now = Date()
                if now.timeIntervalSince(lastPush) >= 0.06 {
                    lastPush = now
                    onDelta(totalReasoning, totalContent)
                }
            }
        }

        onDelta(totalReasoning, totalContent)
        return (totalReasoning, totalContent)
    }

    private func runPipeline(config: AppConfig) async {
        do {
            let path = self.imagePath
            let maxDim = config.max_image_dimension
            let quality = config.jpeg_quality
            let prepared = try await Task.detached(priority: .userInitiated) {
                try HUDController.prepareImageBase64(path: path, maxDim: maxDim, quality: quality)
            }.value

            if deleteAfterRead {
                try? FileManager.default.removeItem(atPath: path)
            }

            let dataUrl = "data:\(prepared.mime);base64,\(prepared.base64)"
            pushUI(["phase": "thinking", "reasoningChars": 0])

            let session = makeSession()
            let t0 = Date()

            let body: [String: Any] = [
                "model": config.model,
                "reasoning_effort": config.reasoning_effort,
                "thinking": ["type": "enabled"],
                "stream": true,
                "messages": [
                    ["role": "system", "content": config.system_prompt],
                    [
                        "role": "user",
                        "content": [
                            ["type": "text", "text": "直接给答案"],
                            ["type": "image_url", "image_url": ["url": dataUrl]]
                        ]
                    ]
                ]
            ]

            let result = try await streamDeepSeek(session: session, config: config, body: body) { [weak self] reasoning, content in
                if content.isEmpty {
                    self?.pushUI(["phase": "thinking", "reasoningChars": reasoning.count])
                } else {
                    self?.pushUI(["phase": "streaming", "answerText": content])
                }
            }

            let finalAnswer = result.content.trimmingCharacters(in: .whitespacesAndNewlines)
            fputs(String(format: "[DeepSeekHUD] %@(%@) done in %.2fs, reasoning=%d chars, answer=%d chars\n", config.model, config.reasoning_effort, Date().timeIntervalSince(t0), result.reasoning.count, finalAnswer.count), stderr)

            if config.auto_copy && !finalAnswer.isEmpty {
                copyToClipboard(finalAnswer)
            }

            pushUI([
                "phase": "done",
                "answerText": finalAnswer,
                "autoCopied": config.auto_copy && !finalAnswer.isEmpty
            ])
        } catch {
            fputs("[DeepSeekHUD] Error: \(error.localizedDescription)\n", stderr)
            if !Task.isCancelled {
                pushUI(["phase": "error", "error": error.localizedDescription])
            }
        }
    }
}

// MARK: - Single Instance PID Guard

let pidFile = "/tmp/deepseek_hud.pid"

func enforceSingleInstance() {
    if let content = try? String(contentsOfFile: pidFile, encoding: .utf8),
       let oldPid = Int32(content.trimmingCharacters(in: .whitespacesAndNewlines)),
       oldPid > 1,
       oldPid != getpid() {
        if kill(oldPid, 0) == 0 {
            kill(oldPid, SIGTERM)
            usleep(120_000)
        }
    }
    try? "\(getpid())\n".write(toFile: pidFile, atomically: true, encoding: .utf8)
}

func cleanupPidIfSelf() {
    if let content = try? String(contentsOfFile: pidFile, encoding: .utf8),
       let recorded = Int32(content.trimmingCharacters(in: .whitespacesAndNewlines)),
       recorded == getpid() {
        try? FileManager.default.removeItem(atPath: pidFile)
    }
}

// MARK: - Entry Point

let args = CommandLine.arguments
var imagePath = ""
var deleteAfterRead = false

var i = 1
while i < args.count {
    if args[i] == "--delete-after-read" {
        deleteAfterRead = true
    } else if imagePath.isEmpty {
        imagePath = args[i]
    }
    i += 1
}

guard !imagePath.isEmpty else {
    fputs("Usage: DeepSeekHUD [--delete-after-read] <image_path>\n", stderr)
    exit(1)
}

enforceSingleInstance()

let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
let baseDir = execURL.deletingLastPathComponent()

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let controller = HUDController(imagePath: imagePath, deleteAfterRead: deleteAfterRead, baseDir: baseDir)
    app.delegate = controller
    app.run()
}
