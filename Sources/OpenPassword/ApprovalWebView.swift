import AppKit
import Foundation
import WebKit

/// Hosts the approval prompt page (Resources/Web/approval.html), which is built on the
/// OpenCode Console components. Native code stays the only place that decides: the page
/// only reports button presses and a typed master password back to the panel model.
@MainActor
final class ApprovalWebView: NSView, WKScriptMessageHandler, WKNavigationDelegate {
    let webView: WKWebView
    private let model: ApprovalPanelModel
    private var ready = false
    private var glassView: NSVisualEffectView?
    /// Matches `#approval { padding: 20px }` in approval.css.
    static let cardInset: CGFloat = 20
    var onHeightChange: ((CGFloat) -> Void)?

    init(model: ApprovalPanelModel) {
        self.model = model
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let controller = WKUserContentController()
        configuration.userContentController = controller
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(frame: NSRect(x: 0, y: 0, width: 560, height: 520))
        controller.add(WeakScriptHandler(self), name: "approval")
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = false
        webView.setValue(false, forKey: "drawsBackground")
        webView.autoresizingMask = [.width, .height]
        webView.frame = bounds
        // Native glass behind the card (Telegram-style floating surface). CSS backdrop-filter
        // cannot blur the desktop, so the blur comes from AppKit and the card turns translucent.
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            let glass = NSVisualEffectView(frame: bounds.insetBy(dx: Self.cardInset, dy: Self.cardInset))
            glass.material = .hudWindow
            glass.blendingMode = .behindWindow
            glass.state = .active
            glass.wantsLayer = true
            glass.layer?.cornerRadius = 12
            glass.layer?.cornerCurve = .continuous
            glass.layer?.masksToBounds = true
            glass.autoresizingMask = [.width, .height]
            addSubview(glass)
            glassView = glass
        }
        addSubview(webView)
        if let url = Bundle.module.url(forResource: "approval", withExtension: "html", subdirectory: "Web") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var acceptsFirstResponder: Bool { true }

    func focusContent() {
        window?.makeFirstResponder(webView)
    }

    // MARK: Native -> page

    func pushBusy(_ busy: Bool) {
        guard ready else { return }
        webView.evaluateJavaScript("window.__opApproval && window.__opApproval.busy(\(busy ? "true" : "false"))")
    }

    func pushError(_ message: String?) {
        guard ready, let message else { return }
        NSSound.beep()
        webView.evaluateJavaScript("window.__opApproval && window.__opApproval.error(\(jsonLiteral(message)))")
    }

    private func pushRequest() {
        let r = model.request
        let brand = AgentBrand.resolve(clientName: r.clientName, tokenName: r.tokenName)
        let payload: [String: Any] = [
            "id": r.id,
            "kind": r.kind,
            "agentName": brand.displayName,
            "logo": AgentLogo.dataURL(for: brand) ?? NSNull(),
            "tokenName": r.tokenName,
            "clientName": r.clientName,
            "tool": r.tool,
            "itemTitle": r.itemTitle,
            "vaultName": r.vaultName,
            "reason": r.reason,
            "riskText": r.riskText,
            "detail": r.detail,
            "ruleName": r.ruleName,
            "options": r.options,
            "biometricAvailable": r.biometricAvailable,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload), let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__opApproval.render(\(json))")
    }

    private func jsonLiteral(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]), let json = String(data: data, encoding: .utf8) else { return "\"\"" }
        return String(json.dropFirst().dropLast())
    }

    // MARK: Page -> native

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "approval", let body = message.body as? [String: Any], let op = body["op"] as? String else { return }
        switch op {
        case "ready":
            ready = true
            if glassView != nil { webView.evaluateJavaScript("document.body.classList.add('op-glass')") }
            pushRequest()
        case "size":
            if let height = body["height"] as? Double { onHeightChange?(CGFloat(height)) }
        case "approve", "deny":
            guard (body["id"] as? String) == model.request.id else { return }
            let duration = (body["duration"] as? Int) ?? (body["duration"] as? Double).map { Int($0) }
            if op == "approve" {
                let password = body["password"] as? String
                if let password {
                    model.usePassword = true
                    model.password = password
                } else {
                    model.usePassword = false
                    model.password = ""
                }
                model.submit(approved: true, duration: duration)
                model.password = ""
            } else {
                model.submit(approved: false)
            }
        default:
            break
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        // The prompt is one local page. Block every other navigation.
        decisionHandler(navigationAction.request.url?.isFileURL == true && navigationAction.navigationType == .other ? .allow : .cancel)
    }
}

/// Breaks the retain cycle between WKUserContentController and its handler.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// Real agent logos: the icon of the agent's app when it is installed on this Mac.
/// No third-party brand mark ships with OpenPassword, and nothing is downloaded.
/// Without an installed app the popup shows the monogram tile.
enum AgentLogo {
    private static let appBundleIDs: [String: [String]] = [
        "Claude": ["com.anthropic.claudefordesktop", "com.anthropic.claude"],
        "OpenAI": ["com.openai.chat", "com.openai.codex"],
        "Cursor": ["com.todesktop.230313mzl4w4u92"],
        "GitHub Copilot": ["com.microsoft.VSCode", "com.github.GitHubClient"],
        "OpenCode": ["ai.opencode.desktop", "ai.opencode.app"],
    ]
    private static var cache: [String: String] = [:]

    static func dataURL(for brand: AgentBrand) -> String? {
        if let hit = cache[brand.displayName] { return hit }
        var result: String?
        for id in appBundleIDs[brand.displayName] ?? [] {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
               let png = pngData(NSWorkspace.shared.icon(forFile: url.path), side: 128) {
                result = "data:image/png;base64," + png.base64EncodedString()
                break
            }
        }
        if let result { cache[brand.displayName] = result }
        return result
    }

    private static var pathCache: [String: String] = [:]
    static func iconDataURL(forAppAt path: String) -> String? {
        if let hit = pathCache[path] { return hit }
        guard let png = pngData(NSWorkspace.shared.icon(forFile: path), side: 64) else { return nil }
        let url = "data:image/png;base64," + png.base64EncodedString()
        pathCache[path] = url
        return url
    }

    private static func pngData(_ image: NSImage, side: CGFloat) -> Data? {
        let size = NSSize(width: side, height: side)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
