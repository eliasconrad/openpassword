import SwiftUI
import WebKit
import Foundation

struct WebAppView: NSViewRepresentable {
    @Environment(VaultStore.self) private var store

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        #if DEBUG
        configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        #endif

        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "openpassword")
        #if DEBUG
        controller.add(context.coordinator, name: "openpasswordlog")
        let loggingScript = """
        window.addEventListener('error', function (e) {
          try { window.webkit.messageHandlers.openpasswordlog.postMessage('ERROR: ' + e.message + ' @ ' + (e.filename || '') + ':' + e.lineno + ':' + e.colno); } catch (_) {}
        });
        window.addEventListener('unhandledrejection', function (e) {
          try { window.webkit.messageHandlers.openpasswordlog.postMessage('REJECTION: ' + (e.reason && (e.reason.stack || e.reason.message) || e.reason)); } catch (_) {}
        });
        """
        controller.addUserScript(WKUserScript(source: loggingScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        #endif
        configuration.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = false
        webView.setValue(false, forKey: "drawsBackground")
        webView.underPageBackgroundColor = NSColor(calibratedRed: 8 / 255, green: 8 / 255, blue: 8 / 255, alpha: 1)

        context.coordinator.webView = webView
        DispatchQueue.main.async {
            if let window = webView.window { AppLifecycle.shared.registerMainWindow(window) }
        }
        store.onChange = { [weak coordinator = context.coordinator] in
            coordinator?.schedulePush()
        }
        // Approval requests are shown in a native floating panel that works even when
        // the main window is closed and the app is running in the menu bar.
        store.agentPromptSender = { request in
            AppLifecycle.shared.presentApproval(request)
        }
        store.agentPromptDismisser = { id in
            AppLifecycle.shared.dismissApproval(id: id)
        }

        if let url = Bundle.module.url(forResource: "index", withExtension: "html", subdirectory: "Web")
            ?? Bundle.module.url(forResource: "index", withExtension: "html") {
            context.coordinator.webRoot = url.deletingLastPathComponent().standardizedFileURL
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.loadHTMLString("<html><body style='background:#080808;color:#fafafa;font-family:-apple-system;padding:40px'>OpenPassword web resources are missing.</body></html>", baseURL: nil)
        }
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let store: VaultStore
        weak var webView: WKWebView?
        var webRoot: URL?
        private var pageReady = false
        private var pushScheduled = false

        init(store: VaultStore) {
            self.store = store
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            #if DEBUG
            if message.name == "openpasswordlog" {
                NSLog("OpenPassword JS: %@", String(describing: message.body))
                return
            }
            #else
            guard message.name == "openpassword" else { return }
            #endif
            guard message.name == "openpassword",
                  let body = message.body as? [String: Any],
                  let id = body["id"] as? Int,
                  let action = body["action"] as? String else { return }
            let payload = body["payload"] as? [String: Any] ?? [:]
            Task { @MainActor in
                let response = await self.store.handleWebAction(action: action, payload: payload)
                self.sendResponse(id: id, response: response)
            }
        }

        /// Store generation of the last snapshot the page received (reply or push).
        private var sentGeneration = -1

        private func sendResponse(id: Int, response: [String: Any]) {
            guard let webView else { return }
            // The reply already carries the current snapshot: the push for this change is not needed.
            if response["snapshot"] != nil { sentGeneration = store.changeGeneration }
            guard JSONSerialization.isValidJSONObject(response),
                  let data = try? JSONSerialization.data(withJSONObject: response, options: [.withoutEscapingSlashes]),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.__ovResponse(\(id), \(json));", completionHandler: nil)
        }

        func schedulePush() {
            guard pageReady, !pushScheduled else { return }
            pushScheduled = true
            DispatchQueue.main.async { [weak self] in
                self?.pushScheduled = false
                self?.pushSnapshot()
            }
        }

        func pushSnapshot() {
            guard pageReady, let webView else { return }
            // Skip only an unlocked duplicate; a locked state is always pushed.
            guard !store.isUnlocked || store.changeGeneration != sentGeneration else { return }
            sentGeneration = store.changeGeneration
            let snapshot = store.webSnapshot()
            guard JSONSerialization.isValidJSONObject(snapshot),
                  let data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.withoutEscapingSlashes]),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.__ovPush(\(json));", completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            pageReady = true
            if let window = webView.window { AppLifecycle.shared.registerMainWindow(window) }
            webView.evaluateJavaScript("document.body.classList.add('ov-mac');", completionHandler: nil)
            #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            if let route = environment["OPENPASSWORD_DEBUG_PAGE"], !route.isEmpty {
                let pieces = route.split(separator: ":").map(String.init)
                let page = pieces[0]
                let options: String
                if pieces.count > 1, pieces[0] == "settings" {
                    options = "{\"tab\":\"\(pieces[1])\"}"
                } else if pieces.count > 1, pieces[0] == "items" {
                    options = "{\"mode\":\"\(pieces[1])\"}"
                } else if pieces.count > 1, pieces[0] == "watchtower" {
                    options = "{\"filter\":\"\(pieces[1])\"}"
                } else if pieces.count > 1, pieces[0] == "rules" {
                    options = "{\"open\":\"\(pieces[1])\"}"
                } else {
                    options = "{}"
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    webView.evaluateJavaScript("window.__ovDevNavigate && window.__ovDevNavigate('\(page)', \(options));", completionHandler: nil)
                }
            }
            if let js = environment["OPENPASSWORD_DEBUG_JS"], !js.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    webView.evaluateJavaScript(js, completionHandler: nil)
                }
            }
            #endif
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                if navigationAction.navigationType == .linkActivated {
                    NSWorkspace.shared.open(url)
                }
                decisionHandler(.cancel)
                return
            }
            if url.isFileURL {
                let target = url.standardizedFileURL.path
                let root = webRoot?.path ?? ""
                if !root.isEmpty && (target == root || target.hasPrefix(root + "/")) {
                    decisionHandler(.allow)
                } else {
                    decisionHandler(.cancel)
                }
                return
            }
            decisionHandler(.cancel)
        }
    }
}
