// Floating Camera — MIT License. See LICENSE.

import AppKit

struct AboutInfo: Equatable {
    let version: String
    let license: String
    let repoURL: URL
    let licenseURL: URL
    let author: String
    let authorURL: URL

    static func make(version: String, owner: String?, repo: String?) -> AboutInfo {
        func slug(_ value: String?, fallback: String) -> String {
            guard let value, !value.isEmpty, !value.hasPrefix("__") else { return fallback }
            return value
        }
        let owner = slug(owner, fallback: "neo22s")
        let repo = slug(repo, fallback: "floating-cam")
        let repoURL = URL(string: "https://github.com/\(owner)/\(repo)")
            ?? URL(string: "https://github.com/neo22s/floating-cam")!
        return AboutInfo(
            version: version,
            license: "MIT License",
            repoURL: repoURL,
            licenseURL: repoURL.appendingPathComponent("blob/master/LICENSE"),
            author: "Chema (@neo22s)",
            authorURL: URL(string: "https://github.com/neo22s")!
        )
    }

    static func current(bundle: Bundle = .main) -> AboutInfo {
        make(
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—",
            owner: bundle.object(forInfoDictionaryKey: "FCGitHubOwner") as? String,
            repo: bundle.object(forInfoDictionaryKey: "FCGitHubRepo") as? String
        )
    }
}

final class AboutWindowController: NSObject {
    private enum LinkTag: Int {
        case license = 1
        case repository
        case author
    }

    private var window: NSWindow?
    private var info: AboutInfo?

    func show() {
        window?.orderOut(nil)
        let info = AboutInfo.current()
        self.info = info
        let window = makeWindow(info: info)
        self.window = window
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.orderOut(nil)
        window = nil
    }

    private func makeWindow(info: AboutInfo) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.s("About Floating Camera", "Acerca de Floating Camera")
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.backgroundColor = .windowBackgroundColor

        let content = NSView()
        window.contentView = content

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20)
        ])

        let iconView = NSImageView(image: NSApp.applicationIconImage)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 72),
            iconView.heightAnchor.constraint(equalToConstant: 72)
        ])
        stack.addArrangedSubview(iconView)

        let nameLabel = NSTextField(labelWithString: "Floating Camera")
        nameLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        stack.addArrangedSubview(nameLabel)

        let versionLabel = NSTextField(
            labelWithString: L10n.s("Version \(info.version)", "Versión \(info.version)")
        )
        versionLabel.font = .systemFont(ofSize: 12)
        versionLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(versionLabel)
        stack.setCustomSpacing(14, after: versionLabel)

        stack.addArrangedSubview(infoRow(
            label: L10n.s("License", "Licencia"),
            value: info.license,
            tag: .license,
            url: info.licenseURL
        ))
        stack.addArrangedSubview(infoRow(
            label: L10n.s("Repository", "Repositorio"),
            value: info.repoURL.absoluteString,
            tag: .repository,
            url: info.repoURL
        ))
        let authorRow = infoRow(
            label: L10n.s("Author", "Autor"),
            value: info.author,
            tag: .author,
            url: info.authorURL
        )
        stack.addArrangedSubview(authorRow)

        let credit = NSTextField(
            wrappingLabelWithString: L10n.s(
                "Based on Floating Camera by Tomás Menezes",
                "Basado en Floating Camera de Tomás Menezes"
            )
        )
        credit.font = .systemFont(ofSize: 11)
        credit.textColor = .tertiaryLabelColor
        credit.alignment = .center
        credit.maximumNumberOfLines = 2
        stack.setCustomSpacing(12, after: authorRow)
        stack.addArrangedSubview(credit)

        content.layoutSubtreeIfNeeded()
        let height = ceil(stack.fittingSize.height + 38)
        window.setContentSize(NSSize(width: 380, height: height))
        content.layoutSubtreeIfNeeded()
        return window
    }

    private func infoRow(
        label: String,
        value: String,
        tag: LinkTag,
        url: URL
    ) -> NSStackView {
        let titleLabel = NSTextField(labelWithString: label)
        titleLabel.font = .systemFont(ofSize: 12)
        titleLabel.textColor = .secondaryLabelColor

        let button = NSButton(title: value, target: self, action: #selector(openLink(_:)))
        button.isBordered = false
        button.tag = tag.rawValue
        button.contentTintColor = .linkColor
        button.attributedTitle = NSAttributedString(
            string: value,
            attributes: [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
        )
        button.toolTip = url.absoluteString

        let row = NSStackView(views: [titleLabel, button])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6
        return row
    }

    @objc private func openLink(_ sender: NSButton) {
        guard let info, let tag = LinkTag(rawValue: sender.tag) else { return }
        let url: URL
        switch tag {
        case .license: url = info.licenseURL
        case .repository: url = info.repoURL
        case .author: url = info.authorURL
        }
        NSWorkspace.shared.open(url)
    }
}
