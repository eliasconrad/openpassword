import AppKit
import AuthenticationServices

/// macOS AutoFill for OpenPassword: Safari and password fields in every app.
///
/// - The list shows logins saved for the website macOS names first; search finds any login.
/// - Picking a login that is not saved for that website asks once more before it fills.
/// - Locked vault: the user unlocks in OpenPassword (Touch ID or password); the sheet waits.
/// - No secret is stored here. Each fill asks the app, which checks the website again and
///   writes the fill to the activity log.
@objc(CredentialProviderViewController)
final class CredentialProviderViewController: ASCredentialProviderViewController {
    private enum Mode { case passwords, oneTimeCodes }

    private struct Row {
        let id: String
        let title: String
        let username: String
        let host: String
        let match: String?
    }

    private let client = AppClient()
    private let queue = DispatchQueue(label: "eu.eliasconrad.openpassword.autofill")
    private var mode: Mode = .passwords
    private var services: [ASCredentialServiceIdentifier] = []
    private var rows: [Row] = []
    private var pendingRequest: ASCredentialRequest?
    private var pollTimer: Timer?
    private var searchWork: DispatchWorkItem?

    private let ui = AutoFillView()

    override func loadView() {
        view = ui
        preferredContentSize = NSSize(width: 440, height: 460)
        ui.table.dataSource = self
        ui.table.delegate = self
        ui.table.target = self
        ui.table.doubleAction = #selector(fillSelected)
        ui.search.target = self
        ui.search.action = #selector(searchChanged)
        ui.fillButton.target = self
        ui.fillButton.action = #selector(fillSelected)
        ui.cancelButton.target = self
        ui.cancelButton.action = #selector(cancel)
        ui.unlockButton.target = self
        ui.unlockButton.action = #selector(unlock)
        ui.doneButton.target = self
        ui.doneButton.action = #selector(finishConfiguration)
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        pollTimer?.invalidate()
        pollTimer = nil
    }

    // MARK: - System entry points

    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        start(mode: .passwords, services: serviceIdentifiers)
    }

    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier], requestParameters: ASPasskeyCredentialRequestParameters) {
        start(mode: .passwords, services: serviceIdentifiers)
    }

    @available(macOS 15.0, *)
    override func prepareOneTimeCodeCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        start(mode: .oneTimeCodes, services: serviceIdentifiers)
    }

    /// QuickType bar pick: fill at once when the vault is unlocked, otherwise macOS shows the sheet.
    override func provideCredentialWithoutUserInteraction(for credentialRequest: ASCredentialRequest) {
        guard let (itemID, service, otp) = Self.parse(credentialRequest) else {
            fail(.credentialIdentityNotFound)
            return
        }
        queue.async { [weak self] in
            guard let self else { return }
            switch self.fillCall(itemID: itemID, services: [service], otp: otp, picked: false, confirmedMismatch: false) {
            case .success(let reply): DispatchQueue.main.async { self.complete(reply, otp: otp) }
            case .failure(let code): DispatchQueue.main.async { self.fail(code == "item" || code == "domain" ? .credentialIdentityNotFound : .userInteractionRequired) }
            }
        }
    }

    /// QuickType pick while locked: unlock, then fill the item the user picked.
    override func prepareInterfaceToProvideCredential(for credentialRequest: ASCredentialRequest) {
        pendingRequest = credentialRequest
        if let (_, service, otp) = Self.parse(credentialRequest) {
            mode = otp ? .oneTimeCodes : .passwords
            services = [service]
        }
        refreshState()
    }

    override func prepareInterfaceForExtensionConfiguration() {
        ui.show(.configured)
    }

    // MARK: - Flow

    private func start(mode: Mode, services: [ASCredentialServiceIdentifier]) {
        self.mode = mode
        self.services = services
        ui.setContext(services.first.map { Self.displayHost($0) }, otp: mode == .oneTimeCodes)
        refreshState()
    }

    /// Status first: start the app if it is not running, show the lock screen if locked.
    private func refreshState(launchIfNeeded: Bool = true) {
        ui.show(.loading)
        queue.async { [weak self] in
            guard let self else { return }
            var result = self.client.call("status", timeout: 3)
            if case .failure(.notRunning) = result, launchIfNeeded {
                self.client.launchApp()
                for _ in 0..<20 {
                    Thread.sleep(forTimeInterval: 0.5)
                    result = self.client.call("status", timeout: 2)
                    if case .failure(.notRunning) = result { continue }
                    break
                }
            }
            DispatchQueue.main.async {
                switch result {
                case .success(let status):
                    if status["unlocked"] as? Bool == true { self.unlocked() } else { self.ui.show(.locked) }
                case .failure(.notRunning): self.ui.show(.message("OpenPassword is not running", "Open OpenPassword, then try again."))
                case .failure(.notPaired): self.ui.show(.message("AutoFill is not set up", "Unlock OpenPassword once. It turns on AutoFill for this Mac."))
                case .failure(.untrusted): self.ui.show(.message("Connection refused", "A different program answered on the OpenPassword port. Nothing was sent."))
                case .failure(.http(let code)): self.ui.show(.message("Something went wrong", "OpenPassword answered with error \(code)."))
                }
            }
        }
    }

    private func unlocked() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let request = pendingRequest, let (itemID, service, otp) = Self.parse(request) {
            pendingRequest = nil
            fill(itemID: itemID, services: [service], otp: otp, picked: false, confirmedMismatch: false)
            return
        }
        ui.show(.list)
        loadRows(query: "")
        view.window?.makeFirstResponder(ui.search)
    }

    @objc private func unlock() {
        queue.async { [weak self] in _ = self?.client.call("unlock", timeout: 5) }
        ui.showUnlockWaiting()
        pollTimer?.invalidate()
        var ticks = 0
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            ticks += 1
            if ticks > 180 { timer.invalidate(); self.ui.show(.locked); return }
            self.queue.async {
                guard case .success(let status) = self.client.call("status", timeout: 2), status["unlocked"] as? Bool == true else { return }
                DispatchQueue.main.async { self.unlocked() }
            }
        }
    }

    @objc private func searchChanged() {
        searchWork?.cancel()
        let query = ui.search.stringValue
        let work = DispatchWorkItem { [weak self] in self?.loadRows(query: query) }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func loadRows(query: String) {
        let body: [String: Any] = ["services": Self.serviceBody(services), "query": query, "otp": mode == .oneTimeCodes]
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.client.call("autofill/list", body)
            DispatchQueue.main.async {
                guard case .success(let reply) = result else { self.refreshState(launchIfNeeded: false); return }
                if reply["code"] as? String == "locked" { self.ui.show(.locked); return }
                self.rows = (reply["items"] as? [[String: Any]] ?? []).map {
                    Row(id: $0["id"] as? String ?? "", title: $0["title"] as? String ?? "", username: $0["username"] as? String ?? "",
                        host: $0["host"] as? String ?? "", match: $0["match"] as? String)
                }
                self.ui.table.reloadData()
                if !self.rows.isEmpty { self.ui.table.selectRowIndexes([0], byExtendingSelection: false) }
                self.ui.setEmpty(self.rows.isEmpty, searching: !query.isEmpty)
                self.ui.fillButton.isEnabled = !self.rows.isEmpty
            }
        }
    }

    @objc private func fillSelected() {
        let index = ui.table.selectedRow
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        let otp = mode == .oneTimeCodes
        guard row.match == nil, let host = services.first.map(Self.displayHost) else {
            fill(itemID: row.id, services: services, otp: otp, picked: true, confirmedMismatch: false)
            return
        }
        // The login is not saved for this website: one more, explicit yes.
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Fill \(row.title) into \(host)?"
        alert.informativeText = row.host.isEmpty
            ? "This login is not saved for \(host). Fill it only if you trust this website."
            : "This login is saved for \(row.host), not for \(host). Fill it only if both belong to the same service."
        alert.addButton(withTitle: "Fill anyway")
        alert.addButton(withTitle: "Cancel")
        guard let window = view.window else { return }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            self.fill(itemID: row.id, services: self.services, otp: otp, picked: true, confirmedMismatch: true)
        }
    }

    private func fill(itemID: String, services: [ASCredentialServiceIdentifier], otp: Bool, picked: Bool, confirmedMismatch: Bool) {
        ui.fillButton.isEnabled = false
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.fillCall(itemID: itemID, services: services, otp: otp, picked: picked, confirmedMismatch: confirmedMismatch)
            DispatchQueue.main.async {
                switch result {
                case .success(let reply): self.complete(reply, otp: otp)
                case .failure(let code):
                    if code == "locked" { self.ui.show(.locked); return }
                    self.ui.fillButton.isEnabled = true
                    self.ui.flash(code == "rate" ? "Too many fills in a short time. Try again in a few minutes." : "OpenPassword did not fill this login.")
                }
            }
        }
    }

    /// Blocking. The error is the app's code ("locked", "domain", "item", "rate") or "transport".
    private func fillCall(itemID: String, services: [ASCredentialServiceIdentifier], otp: Bool, picked: Bool, confirmedMismatch: Bool) -> Result<[String: Any], FillError> {
        let body: [String: Any] = ["itemId": itemID, "services": Self.serviceBody(services), "picked": picked, "confirmedMismatch": confirmedMismatch]
        switch client.call(otp ? "autofill/otp" : "autofill/fill", body) {
        case .success(let reply):
            if reply["ok"] as? Bool == true { return .success(reply) }
            return .failure(FillError(reply["code"] as? String ?? "error"))
        case .failure:
            return .failure(FillError("transport"))
        }
    }

    private func complete(_ reply: [String: Any], otp: Bool) {
        if otp {
            guard #available(macOS 15.0, *), let code = reply["code"] as? String else { fail(.failed); return }
            extensionContext.completeOneTimeCodeRequest(using: ASOneTimeCodeCredential(code: code))
            return
        }
        let credential = ASPasswordCredential(user: reply["username"] as? String ?? "", password: reply["password"] as? String ?? "")
        extensionContext.completeRequest(withSelectedCredential: credential)
    }

    @objc private func cancel() { fail(.userCanceled) }

    @objc private func finishConfiguration() { extensionContext.completeExtensionConfigurationRequest() }

    private func fail(_ code: ASExtensionError.Code) {
        pollTimer?.invalidate()
        extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: code.rawValue))
    }

    // MARK: - Helpers

    struct FillError: Error, Equatable, ExpressibleByStringLiteral {
        let code: String
        init(_ code: String) { self.code = code }
        init(stringLiteral value: String) { code = value }
        static func == (lhs: FillError, rhs: String) -> Bool { lhs.code == rhs }
    }

    private static func parse(_ request: ASCredentialRequest) -> (String, ASCredentialServiceIdentifier, Bool)? {
        if let identity = request.credentialIdentity as? ASPasswordCredentialIdentity, let id = identity.recordIdentifier {
            return (id, identity.serviceIdentifier, false)
        }
        if #available(macOS 15.0, *), let identity = request.credentialIdentity as? ASOneTimeCodeCredentialIdentity, let id = identity.recordIdentifier {
            return (id, identity.serviceIdentifier, true)
        }
        return nil
    }

    private static func serviceBody(_ services: [ASCredentialServiceIdentifier]) -> [[String: String]] {
        services.map { ["id": $0.identifier, "type": $0.type == .URL ? "url" : "domain"] }
    }

    static func displayHost(_ service: ASCredentialServiceIdentifier) -> String {
        if service.type == .URL, let host = URL(string: service.identifier)?.host { return host }
        return service.identifier
    }
}

extension CredentialProviderViewController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = (tableView.makeView(withIdentifier: LoginCell.id, owner: nil) as? LoginCell) ?? LoginCell()
        let item = rows[row]
        cell.configure(title: item.title, subtitle: item.username.isEmpty ? item.host : item.username, matched: item.match != nil)
        return cell
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 48 }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { LoginRowView() }
}
