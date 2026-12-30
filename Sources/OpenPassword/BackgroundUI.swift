import AppKit
import SwiftUI
import Combine

/// Owns the background app behaviour: menu bar item, keeping the app alive after the
/// main window closes, and native approval panels that appear on any Space even when
/// the main window is closed. Modelled after 1Password's tray + auth prompt panel.
@MainActor
final class AppLifecycle {
    static let shared = AppLifecycle()

    var store: VaultStore?
    var mainWindow: NSWindow?
    private var approvalController: ApprovalPanelController?
    private var closeObserver: NSObjectProtocol?
    var onStatusChange: (() -> Void)?
    private(set) var pendingApprovalCount = 0

    /// Set when an agent bridge launched the app (`--background`): start in the menu bar only.
    let launchedInBackground = CommandLine.arguments.contains("--background")
    private var hidBackgroundLaunchWindow = false

    func registerMainWindow(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        mainWindow = window
        if launchedInBackground, !hidBackgroundLaunchWindow {
            hidBackgroundLaunchWindow = true
            window.orderOut(nil)
            NSApp.setActivationPolicy(.accessory)
        }
        window.isReleasedWhenClosed = false
        window.title = "OpenPassword"
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.mainWindowDidClose() }
        }
    }

    private func mainWindowDidClose() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard let self else { return }
            let hasVisibleMain = NSApp.windows.contains { !($0 is NSPanel) && $0.isVisible }
            if hasVisibleMain { return }
            // Keep running in the menu bar (accessory mode hides the Dock icon).
            NSApp.setActivationPolicy(.accessory)
            let keep = self.store?.state?.settings.keepInMenuBar ?? true
            if !keep { NSApp.terminate(nil) }
        }
    }

    func showMainWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let window = mainWindow {
            window.makeKeyAndOrderFront(nil)
        } else if let window = NSApp.windows.first(where: { !($0 is NSPanel) }) {
            mainWindow = window
            window.isReleasedWhenClosed = false
            window.makeKeyAndOrderFront(nil)
        }
    }

    func presentApproval(_ request: AgentApprovalRequest) {
        guard let store else { return }
        if approvalController == nil { approvalController = ApprovalPanelController(store: store) }
        approvalController?.present(request)
    }

    func dismissApproval(id: String) {
        approvalController?.dismiss(id: id)
    }

    func setPendingApprovalCount(_ count: Int) {
        pendingApprovalCount = count
        onStatusChange?()
    }

    func notifyStoreChanged() {
        onStatusChange?()
    }
}

// MARK: - App delegate and menu bar

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var pendingItem: NSMenuItem?
    private var lockItem: NSMenuItem?
    private var leasesItem: NSMenuItem?
    private var keepItem: NSMenuItem?
    private var updateItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(AppLifecycle.shared.launchedInBackground ? .accessory : .regular)
        AppUpdater.shared.onChange = { [weak self] in
            AppLifecycle.shared.store?.notifyChange()
            self?.refresh()
        }
        AppUpdater.shared.start()
        AgentUnlockNotifier.shared.configure()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "OpenPassword")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "OpenPassword"
        }
        let menu = NSMenu()
        menu.delegate = self
        let open = NSMenuItem(title: "Open OpenPassword", action: #selector(openMain), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        let lock = NSMenuItem(title: "Lock Vault", action: #selector(lockVault), keyEquivalent: "")
        lock.target = self
        menu.addItem(lock)
        let leases = NSMenuItem(title: "End All Agent Sessions", action: #selector(endLeases), keyEquivalent: "")
        leases.target = self
        menu.addItem(leases)
        menu.addItem(.separator())
        let pending = NSMenuItem(title: "No pending approvals", action: nil, keyEquivalent: "")
        pending.isEnabled = false
        menu.addItem(pending)
        menu.addItem(.separator())
        let keep = NSMenuItem(title: "Keep in Menu Bar", action: #selector(toggleKeepInMenuBar), keyEquivalent: "")
        keep.target = self
        menu.addItem(keep)
        if AppUpdater.shared.isConfigured {
            let update = NSMenuItem(title: "Check for Updates…", action: #selector(AppUpdater.updateNow(_:)), keyEquivalent: "")
            update.target = AppUpdater.shared
            menu.addItem(update)
            updateItem = update
        }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit OpenPassword", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        item.menu = menu
        statusItem = item
        pendingItem = pending
        lockItem = lock
        leasesItem = leases
        keepItem = keep
        AppLifecycle.shared.onStatusChange = { [weak self] in self?.refresh() }
        refresh()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { AppLifecycle.shared.showMainWindow() }
        return true
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }

    private func refresh() {
        let store = AppLifecycle.shared.store
        let unlocked = store?.isUnlocked ?? false
        let pending = AppLifecycle.shared.pendingApprovalCount
        let activeLeases = (store?.state?.agentLeases.filter { $0.isActive }.count ?? 0) + (store?.retainedLeases.count ?? 0)
        lockItem?.isEnabled = unlocked
        leasesItem?.isEnabled = unlocked || activeLeases > 0
        leasesItem?.title = activeLeases > 0 ? "End All Agent Sessions (\(activeLeases))" : "End All Agent Sessions"
        pendingItem?.title = pending == 0 ? "No pending approvals" : "\(pending) pending approval\(pending == 1 ? "" : "s")"
        keepItem?.state = (store?.state?.settings.keepInMenuBar ?? true) ? .on : .off
        let updater = AppUpdater.shared
        if let version = updater.availableVersion {
            updateItem?.title = updater.readyToInstall ? "Update Now and Restart (\(version))" : "Update to \(version)…"
        } else {
            updateItem?.title = "Check for Updates…"
        }
        let symbol = pending > 0 ? "exclamationmark.shield.fill" : (unlocked ? "lock.open.fill" : "lock.fill")
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "OpenPassword")
            ?? NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "OpenPassword")
        image?.isTemplate = true
        statusItem?.button?.image = image
        statusItem?.button?.toolTip = pending > 0 ? "OpenPassword: \(pending) pending approval\(pending == 1 ? "" : "s")" : (unlocked ? "OpenPassword: unlocked" : "OpenPassword: locked")
    }

    @objc private func openMain() { AppLifecycle.shared.showMainWindow() }
    @objc private func lockVault() { AppLifecycle.shared.store?.lock() }
    @objc private func endLeases() { AppLifecycle.shared.store?.revokeAllLeases() }
    @objc private func toggleKeepInMenuBar() {
        guard let store = AppLifecycle.shared.store, let current = store.state?.settings.keepInMenuBar else { return }
        store.setKeepInMenuBar(!current)
    }
    @objc private func quitApp() { NSApp.terminate(nil) }
}

// MARK: - Approval panel controller

/// Borderless floating panel that can become key and accepts clicks without a Dock icon.
private final class ApprovalPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class ApprovalPanelController {
    private let store: VaultStore
    private var panel: ApprovalPanel?
    private var hostingView: ApprovalWebView?
    private var contentHeight: CGFloat = 520
    private var current: AgentApprovalRequest?
    private var queue: [AgentApprovalRequest] = []
    private var model: ApprovalPanelModel?
    private var screenObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    private let panelWidth: CGFloat = 560

    init(store: VaultStore) {
        self.store = store
        // Keep the panel centered when displays, resolution, or Spaces geometry change.
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.recenter() }
        }
    }

    func present(_ request: AgentApprovalRequest) {
        if queue.contains(where: { $0.id == request.id }) || current?.id == request.id { return }
        queue.append(request)
        updateCount()
        if current == nil { showNext() }
    }

    func dismiss(id: String) {
        if current?.id == id {
            closeCurrent()
        } else if let index = queue.firstIndex(where: { $0.id == id }) {
            queue.remove(at: index)
            updateCount()
        }
    }

    private func updateCount() {
        AppLifecycle.shared.setPendingApprovalCount(queue.count + (current == nil ? 0 : 1))
    }

    private func closeCurrent() {
        cancellables.removeAll()
        current = nil
        model = nil
        hostingView = nil
        panel?.orderOut(nil)
        updateCount()
        if !queue.isEmpty { showNext() }
    }

    private func showNext() {
        guard !queue.isEmpty else { return }
        let request = queue.removeFirst()
        current = request
        cancellables.removeAll()
        let m = ApprovalPanelModel(request: request) { [weak self] approved, duration, password in
            self?.submit(id: request.id, approved: approved, durationMinutes: duration, password: password)
        }
        model = m
        let host = ApprovalWebView(model: m)
        hostingView = host
        if panel == nil { panel = makePanel() }
        guard let panel else { return }
        panel.contentView = host
        host.onHeightChange = { [weak self] height in
            guard let self else { return }
            self.contentHeight = height
            self.resizeAndCenter()
        }
        resizeAndCenter()
        m.$busy.dropFirst().receive(on: RunLoop.main).sink { [weak host] busy in
            host?.pushBusy(busy)
        }.store(in: &cancellables)
        m.$error.dropFirst().receive(on: RunLoop.main).sink { [weak host] error in
            host?.pushError(error)
        }.store(in: &cancellables)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        host.focusContent()
        updateCount()
    }

    private func resizeAndCenter() {
        guard let panel, let host = hostingView else { return }
        let maxHeight = (NSScreen.main?.visibleFrame.height ?? 900) - 40
        let size = NSSize(width: panelWidth, height: min(maxHeight, max(260, contentHeight.rounded(.up))))
        host.frame = NSRect(origin: .zero, size: size)
        if panel.contentView !== host { panel.contentView = host }
        panel.setContentSize(size)
        position(panel, size: size)
    }

    private func recenter() {
        guard let panel, panel.isVisible else { return }
        position(panel, size: panel.frame.size)
    }

    private func makePanel() -> ApprovalPanel {
        let panel = ApprovalPanel(contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: 520), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        return panel
    }

    /// Always centers the approval panel exactly in the middle of the screen where the
    /// pointer is, falling back to the main screen. Called for every request and whenever
    /// the panel size or display geometry changes.
    private func position(_ panel: NSPanel, size: NSSize) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else {
            panel.center()
            return
        }
        let x = (visible.midX - size.width / 2).rounded()
        let y = (visible.midY - size.height / 2).rounded()
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func submit(id: String, approved: Bool, durationMinutes: Int?, password: String?) {
        guard let model, !model.busy else { return }
        model.busy = true
        model.error = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            let result = await self.store.decideAgentPrompt(id: id, approved: approved, durationMinutes: durationMinutes, password: password)
            if result.ok {
                if self.current?.id == id { self.closeCurrent() }
            } else {
                model.busy = false
                model.error = result.error ?? "Could not complete the request."
            }
        }
    }
}

@MainActor
final class ApprovalPanelModel: ObservableObject {
    let request: AgentApprovalRequest
    @Published var busy = false
    @Published var error: String?
    @Published var password = ""
    @Published var usePassword: Bool
    private let submitHandler: (Bool, Int?, String?) -> Void

    init(request: AgentApprovalRequest, submitHandler: @escaping (Bool, Int?, String?) -> Void) {
        self.request = request
        self.usePassword = !request.biometricAvailable
        self.submitHandler = submitHandler
    }

    var usesPasswordField: Bool { usePassword || !request.biometricAvailable }

    func submit(approved: Bool, duration: Int? = nil) {
        guard !busy else { return }
        if approved {
            if usesPasswordField {
                let candidate = password.trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.isEmpty {
                    error = "Enter your master password to approve."
                    return
                }
                submitHandler(true, duration, candidate)
            } else {
                submitHandler(true, duration, "")
            }
        } else {
            submitHandler(false, duration, nil)
        }
    }

    func switchToPassword() {
        guard !busy else { return }
        usePassword = true
        error = nil
    }
}

// MARK: - Agent identity

/// Resolves the requesting agent or MCP client into a name, glyph or bundled logo, and tint.
struct AgentBrand {
    let displayName: String
    let monogram: String
    let symbol: String?
    let colors: [Color]
    let foreground: Color

    static func resolve(clientName: String, tokenName: String) -> AgentBrand {
        let client = clientName.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = tokenName.trimmingCharacters(in: .whitespacesAndNewlines)
        // The token name is the trusted identity: the user typed it when creating the token.
        // The MCP client name is self-reported by the caller, so it never picks the branding.
        let meaningfulClient = !client.isEmpty && client.lowercased() != "mcp client"
        let name = !token.isEmpty ? token : (meaningfulClient ? client : "Agent")
        let lower = name.lowercased()
        let initial = String(name.first(where: { $0.isLetter || $0.isNumber }) ?? "A").uppercased()

        if lower.contains("claude") || lower.contains("anthropic") {
            return AgentBrand(displayName: "Claude", monogram: "C", symbol: "asterisk", colors: [Color(red: 0.94, green: 0.68, blue: 0.55), Color(red: 0.79, green: 0.42, blue: 0.29)], foreground: .white)
        }
        if lower.contains("codex") || lower.contains("openai") || lower.contains("chatgpt") {
            return AgentBrand(displayName: "OpenAI", monogram: "O", symbol: "circle.hexagongrid.fill", colors: [Color(red: 0.18, green: 0.68, blue: 0.56), Color(red: 0.06, green: 0.39, blue: 0.32)], foreground: .white)
        }
        if lower.contains("opencode") {
            return AgentBrand(displayName: "OpenCode", monogram: "O", symbol: nil, colors: [Color(red: 0.25, green: 0.26, blue: 0.30), Color(red: 0.10, green: 0.10, blue: 0.12)], foreground: .white)
        }
        if lower.contains("cursor") {
            return AgentBrand(displayName: "Cursor", monogram: "C", symbol: "cursorarrow", colors: [Color(red: 0.32, green: 0.32, blue: 0.36), Color(red: 0.09, green: 0.09, blue: 0.11)], foreground: .white)
        }
        if lower.contains("copilot") || lower.contains("github") {
            return AgentBrand(displayName: "GitHub Copilot", monogram: "G", symbol: "chevron.left.forwardslash.chevron.right", colors: [Color(red: 0.28, green: 0.29, blue: 0.33), Color(red: 0.11, green: 0.11, blue: 0.13)], foreground: .white)
        }
        if lower.contains("gemini") || lower.contains("google") {
            return AgentBrand(displayName: "Gemini", monogram: "G", symbol: "sparkles", colors: [Color(red: 0.36, green: 0.56, blue: 0.98), Color(red: 0.56, green: 0.36, blue: 0.92)], foreground: .white)
        }
        // Generic agent or app: monogram tile in the OpenPassword accent gradient.
        return AgentBrand(displayName: name, monogram: initial, symbol: nil, colors: [Color(red: 0.35, green: 0.47, blue: 1.0), Color(red: 0.23, green: 0.36, blue: 0.96)], foreground: .white)
    }
}
