import AppKit

/// OpenCode Console look: near-black surfaces, hairline borders, one blue gradient accent.
enum Palette {
    static let background = NSColor(srgbRed: 0.039, green: 0.039, blue: 0.039, alpha: 1)
    static let surface = NSColor(srgbRed: 0.078, green: 0.078, blue: 0.078, alpha: 1)
    static let border = NSColor(white: 1, alpha: 0.08)
    static let text = NSColor(srgbRed: 0.93, green: 0.93, blue: 0.93, alpha: 1)
    static let muted = NSColor(srgbRed: 0.56, green: 0.56, blue: 0.56, alpha: 1)
    static let blueTop = NSColor(srgbRed: 0.353, green: 0.471, blue: 1, alpha: 1)
    static let blue = NSColor(srgbRed: 0.231, green: 0.361, blue: 0.965, alpha: 1)
    static let warning = NSColor(srgbRed: 0.98, green: 0.74, blue: 0.32, alpha: 1)
}

/// Gradient button like the console's primary button.
final class PrimaryButton: NSButton {
    private let gradient = CAGradientLayer()

    init(title: String) {
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 7
        gradient.colors = [Palette.blueTop.cgColor, Palette.blue.cgColor]
        gradient.cornerRadius = 7
        layer?.insertSublayer(gradient, at: 0)
        attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 13, weight: .medium)])
        keyEquivalent = "\r"
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 30).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        gradient.frame = bounds
    }

    override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.45 } }
}

final class SecondaryButton: NSButton {
    init(title: String) {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.borderWidth = 1
        layer?.borderColor = Palette.border.cgColor
        layer?.backgroundColor = Palette.surface.cgColor
        attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: Palette.text, .font: NSFont.systemFont(ofSize: 13, weight: .regular)])
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 30).isActive = true
    }

    required init?(coder: NSCoder) { nil }
}

final class LoginRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 6, dy: 2)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        Palette.blue.withAlphaComponent(0.16).setFill()
        path.fill()
        Palette.blue.withAlphaComponent(0.55).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override var isEmphasized: Bool { get { true } set {} }
}

final class LoginCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("login")
    private let tile = NSTextField(labelWithString: "")
    private let title = NSTextField(labelWithString: "")
    private let subtitle = NSTextField(labelWithString: "")
    private let matchTag = NSTextField(labelWithString: "Saved for this site")

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        tile.wantsLayer = true
        tile.layer?.cornerRadius = 7
        tile.layer?.backgroundColor = Palette.surface.cgColor
        tile.layer?.borderWidth = 1
        tile.layer?.borderColor = Palette.border.cgColor
        tile.alignment = .center
        tile.font = .systemFont(ofSize: 13, weight: .semibold)
        tile.textColor = Palette.text
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.textColor = Palette.text
        title.lineBreakMode = .byTruncatingTail
        subtitle.font = .systemFont(ofSize: 12)
        subtitle.textColor = Palette.muted
        subtitle.lineBreakMode = .byTruncatingTail
        matchTag.font = .systemFont(ofSize: 11, weight: .medium)
        matchTag.textColor = Palette.blueTop
        let text = NSStackView(views: [title, subtitle])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        for v in [tile, text, matchTag] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        matchTag.setContentCompressionResistancePriority(.required, for: .horizontal)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            tile.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            tile.centerYAnchor.constraint(equalTo: centerYAnchor),
            tile.widthAnchor.constraint(equalToConstant: 30),
            tile.heightAnchor.constraint(equalToConstant: 30),
            text.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 12),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.trailingAnchor.constraint(lessThanOrEqualTo: matchTag.leadingAnchor, constant: -8),
            matchTag.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            matchTag.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(title: String, subtitle: String, matched: Bool) {
        self.title.stringValue = title
        self.subtitle.stringValue = subtitle
        tile.stringValue = String(title.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
        matchTag.isHidden = !matched
    }
}

/// The whole sheet. States: loading, locked, list, message, configured.
final class AutoFillView: NSView {
    enum State { case loading, locked, list, configured, message(String, String) }

    let search = NSSearchField()
    let table = NSTableView()
    let fillButton = PrimaryButton(title: "Fill")
    let cancelButton = SecondaryButton(title: "Cancel")
    let unlockButton = PrimaryButton(title: "Unlock OpenPassword")
    let doneButton = PrimaryButton(title: "Done")

    private let heading = NSTextField(labelWithString: "OpenPassword")
    private let context = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let empty = NSTextField(wrappingLabelWithString: "")
    private let center = NSStackView()
    private let centerTitle = NSTextField(labelWithString: "")
    private let centerBody = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let flashLabel = NSTextField(labelWithString: "")
    private let listGroup = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = Palette.background.cgColor
        build()
        show(.loading)
    }

    required init?(coder: NSCoder) { nil }

    private func build() {
        let logo = NSImageView(image: Bundle.main.image(forResource: "Icon") ?? NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil) ?? NSImage())
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        heading.textColor = Palette.text
        context.font = .systemFont(ofSize: 12)
        context.textColor = Palette.muted
        context.lineBreakMode = .byTruncatingMiddle
        let titles = NSStackView(views: [heading, context])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 1
        let header = NSStackView(views: [logo, titles])
        header.spacing = 10
        logo.translatesAutoresizingMaskIntoConstraints = false
        logo.widthAnchor.constraint(equalToConstant: 28).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let divider = NSBox()
        divider.boxType = .custom
        divider.borderWidth = 0
        divider.fillColor = Palette.border

        search.placeholderString = "Search logins"
        search.focusRingType = .none
        search.sendsSearchStringImmediately = true
        search.appearance = NSAppearance(named: .darkAqua)

        let column = NSTableColumn(identifier: LoginCell.id)
        table.addTableColumn(column)
        table.headerView = nil
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .regular
        table.style = .plain
        table.allowsEmptySelection = false
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.automaticallyAdjustsContentInsets = false
        empty.font = .systemFont(ofSize: 12)
        empty.textColor = Palette.muted
        empty.alignment = .center

        flashLabel.font = .systemFont(ofSize: 12)
        flashLabel.textColor = Palette.warning
        flashLabel.isHidden = true

        let buttons = NSStackView(views: [flashLabel, NSView(), cancelButton, fillButton])
        buttons.spacing = 8
        cancelButton.widthAnchor.constraint(equalToConstant: 84).isActive = true
        fillButton.widthAnchor.constraint(equalToConstant: 84).isActive = true

        centerTitle.font = .systemFont(ofSize: 15, weight: .semibold)
        centerTitle.textColor = Palette.text
        centerTitle.alignment = .center
        centerBody.font = .systemFont(ofSize: 12)
        centerBody.textColor = Palette.muted
        centerBody.alignment = .center
        spinner.style = .spinning
        spinner.controlSize = .small
        center.orientation = .vertical
        center.alignment = .centerX
        center.spacing = 10
        center.addArrangedSubview(spinner)
        center.addArrangedSubview(centerTitle)
        center.addArrangedSubview(centerBody)
        center.addArrangedSubview(unlockButton)
        center.addArrangedSubview(doneButton)
        unlockButton.widthAnchor.constraint(equalToConstant: 200).isActive = true
        doneButton.widthAnchor.constraint(equalToConstant: 120).isActive = true
        centerBody.preferredMaxLayoutWidth = 320

        for v in [search, scroll, empty] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; listGroup.addSubview(v) }
        for v in [header, divider, listGroup, center, buttons] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            header.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -18),
            divider.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 14),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),
            listGroup.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 12),
            listGroup.leadingAnchor.constraint(equalTo: leadingAnchor),
            listGroup.trailingAnchor.constraint(equalTo: trailingAnchor),
            listGroup.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -12),
            search.topAnchor.constraint(equalTo: listGroup.topAnchor),
            search.leadingAnchor.constraint(equalTo: listGroup.leadingAnchor, constant: 16),
            search.trailingAnchor.constraint(equalTo: listGroup.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: listGroup.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: listGroup.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: listGroup.bottomAnchor),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            empty.widthAnchor.constraint(equalToConstant: 300),
            center.centerXAnchor.constraint(equalTo: centerXAnchor),
            center.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 10),
            center.widthAnchor.constraint(lessThanOrEqualToConstant: 340),
            buttons.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            buttons.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            buttons.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
        cancelButton.keyEquivalent = "\u{1b}"
    }

    func setContext(_ host: String?, otp: Bool) {
        let what = otp ? "One-time code" : "Login"
        context.stringValue = host.map { "\(what) for \($0)" } ?? "\(what) for this app"
    }

    func show(_ state: State) {
        flashLabel.isHidden = true
        listGroup.isHidden = true
        center.isHidden = false
        spinner.isHidden = true
        spinner.stopAnimation(nil)
        unlockButton.isHidden = true
        doneButton.isHidden = true
        fillButton.isHidden = true
        cancelButton.isHidden = false
        centerBody.isHidden = false
        switch state {
        case .loading:
            spinner.isHidden = false
            spinner.startAnimation(nil)
            centerTitle.stringValue = "Connecting to OpenPassword"
            centerBody.isHidden = true
        case .locked:
            centerTitle.stringValue = "OpenPassword is locked"
            centerBody.stringValue = "Unlock with Touch ID or your master password. This sheet waits for you."
            unlockButton.isHidden = false
            unlockButton.isEnabled = true
        case .list:
            center.isHidden = true
            listGroup.isHidden = false
            fillButton.isHidden = false
        case .configured:
            centerTitle.stringValue = "AutoFill is on"
            centerBody.stringValue = "OpenPassword now offers your logins above password fields in Safari and in apps. Each fill is checked against the website and written to the activity log."
            doneButton.isHidden = false
            cancelButton.isHidden = true
        case .message(let title, let body):
            centerTitle.stringValue = title
            centerBody.stringValue = body
        }
    }

    func showUnlockWaiting() {
        unlockButton.isEnabled = false
        spinner.isHidden = false
        spinner.startAnimation(nil)
        centerBody.stringValue = "Unlock OpenPassword in its window. This sheet continues by itself."
    }

    func setEmpty(_ isEmpty: Bool, searching: Bool) {
        empty.isHidden = !isEmpty
        empty.stringValue = searching ? "No login matches your search." : "No login is saved for this website. Search to pick a different one."
    }

    func flash(_ message: String) {
        flashLabel.stringValue = message
        flashLabel.isHidden = false
    }
}
