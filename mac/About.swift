import AppKit

final class AboutController: NSObject {
    static let website = URL(string: "https://qzzn.com/tools")!
    private var panel: NSWindow?
    func show() {
        if panel == nil { rebuild() }
        NSApp.activate()
        panel?.makeKeyAndOrderFront(nil)
    }
    func reloadLanguage() {
        if panel != nil { rebuild() }
    }
    private func rebuild() {
        let frame = NSRect(x: 0, y: 0, width: 382, height: 378)
        let window =
            panel ?? NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        if panel == nil { window.center() }
        panel = window
        window.isReleasedWhenClosed = false
        window.title = L("关于截屏pro 2.0")
        window.titlebarAppearsTransparent = true
        let page = NSVisualEffectView(frame: frame)
        page.material = .windowBackground
        window.contentView = page
        let icon = NSImageView(frame: .init(x: 135, y: 249, width: 112, height: 112))
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.image = NSApp.applicationIconImage
        page.addSubview(icon)
        func label(
            _ string: String, x: CGFloat = 0, y: CGFloat, width: CGFloat = 382, font: NSFont,
            alignment: NSTextAlignment = .center, color: NSColor = .labelColor
        ) {
            let l = NSTextField(labelWithString: string)
            l.font = font
            l.alignment = alignment
            l.textColor = color
            l.frame = NSRect(x: x, y: y, width: width, height: ceil(font.pointSize * 1.65))
            page.addSubview(l)
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        label("RustScreenshot", y: 206, font: .systemFont(ofSize: 24, weight: .bold))
        let caption = AppLanguage.current == 2 ? "" : L("截屏pro 2.0") + "   ·   "
        label(
            caption + L("版本 %@（%@）", version, build), y: 185, font: .systemFont(ofSize: 12), color: .secondaryLabelColor
        )
        let card = NSBox(frame: NSRect(x: 26, y: 77, width: 330, height: 88))
        card.boxType = .custom
        card.cornerRadius = 16
        card.fillColor = .controlBackgroundColor.withAlphaComponent(0.7)
        card.borderWidth = 0.5
        card.borderColor = .separatorColor
        page.addSubview(card)
        for (i, key) in [L("开发者"), L("网站")].enumerated() {
            label(
                key, x: 44, y: 128 - CGFloat(i) * 36, width: 115, font: .systemFont(ofSize: 13), alignment: .left,
                color: .secondaryLabelColor)
        }
        label("qzzn", x: 176, y: 128, width: 158, font: .systemFont(ofSize: 14, weight: .semibold), alignment: .right)
        let site = NSButton(title: "qzzn.com/tools", target: self, action: #selector(openWebsite))
        site.image = NSImage(systemSymbolName: "arrow.up.right", accessibilityDescription: nil)
        site.imagePosition = .imageTrailing
        site.contentTintColor = .linkColor
        site.attributedTitle = NSAttributedString(
            string: "qzzn.com/tools ",
            attributes: [.foregroundColor: NSColor.linkColor, .font: NSFont.systemFont(ofSize: 13, weight: .medium)])
        site.toolTip = Self.website.absoluteString
        site.setAccessibilityLabel(Self.website.absoluteString)
        site.isBordered = false
        site.sizeToFit()
        site.setFrameOrigin(.init(x: 336 - site.frame.width, y: 92))
        page.addSubview(site)
        let licenses = NSButton(title: L("开源组件与许可"), target: self, action: #selector(openNotices))
        licenses.bezelStyle = .rounded
        licenses.frame = .init(x: 80, y: 23, width: 222, height: 32)
        page.addSubview(licenses)
    }
    @objc private func openWebsite() { NSWorkspace.shared.open(Self.website) }
    @objc private func openNotices() {
        if let url = Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt") {
            NSWorkspace.shared.open(url)
        }
    }
}
