import AppKit
import ServiceManagement

/// Settings use the 2.0 bundle's own defaults domain. The login item is
/// managed by macOS and is only changed from the dedicated checkbox action.
final class ExtraPreferences: NSObject, NSTextFieldDelegate {
    var onChange: (() -> Void)?
    var onAbout: (() -> Void)?
    private let defaults = UserDefaults.standard
    private static var defaultPattern: String { L("截屏pro-yyyyMMdd-HHmmss") }
    private var window: NSWindow?
    private let toolOptions = ToolOptions()
    private let magnify = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let includeCursor = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let showHint = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let copySaved = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let login = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let approval = NSButton(title: "", target: nil, action: nil)
    private let shade = NSSlider(value: 56, minValue: 0, maxValue: 100, target: nil, action: nil)
    private let shadeLabel = NSTextField(labelWithString: "")
    private let history = NSPopUpButton()
    private let language = NSPopUpButton()
    private let fonts = NSPopUpButton()
    private let preview = NSTextField(labelWithString: "")
    private let folder = NSTextField(labelWithString: "")
    private let pattern = NSTextField()
    private let clientID = NSTextField()

    override init() {
        super.init()
        defaults.register(defaults: [
            "cursor": false, "hint": true, "shade": 56, "limit": 0,
            "copySaved": false, "folder": "", "pattern": Self.defaultPattern,
            "fontName": "", "imgurID": "",
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshLogin),
            name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    static func suggestedName() -> String {
        let moment = Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: moment)
        let tokens = [
            ("yyyy", parts.year), ("MM", parts.month), ("dd", parts.day),
            ("HH", parts.hour), ("mm", parts.minute), ("ss", parts.second),
        ]
        let raw = UserDefaults.standard.string(forKey: "pattern") ?? defaultPattern
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = defaultPattern }
        for (key, value) in tokens {
            name = name.replacingOccurrences(of: key, with: String(format: "%0*d", key.count, value ?? 0))
        }
        let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.illegalCharacters)
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))
        name = name.components(separatedBy: illegal).joined(separator: "-").trimmingCharacters(in: edges)
        if ["png", "jpg", "jpeg", "heic", "tif", "tiff", "webp"].contains((name as NSString).pathExtension.lowercased())
        {
            name = (name as NSString).deletingPathExtension
        }
        // Leave enough bytes for an extension and any collision suffix; never split a character.
        var result = ""
        for character in name {
            if result.utf8.count + character.utf8.count > 200 { break }
            result.append(character)
        }
        result = result.trimmingCharacters(in: edges)
        return result.isEmpty ? L("截屏pro-%@", String(Int(moment.timeIntervalSince1970))) : result
    }

    func show() {
        if window == nil { makeWindow() }
        refreshControls()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func reloadLanguage() {
        // Registration-domain defaults follow the language, while any explicit
        // filename template in the app's persistent domain takes precedence.
        defaults.register(defaults: ["pattern": Self.defaultPattern])
        toolOptions.reloadLanguage()
        guard window != nil else { return }
        makeWindow()
        refreshControls()
    }

    private func refreshControls() {
        language.selectItem(at: AppLanguage.selection)
        magnify.state = defaults.bool(forKey: "magnify") ? .on : .off
        includeCursor.state = defaults.bool(forKey: "cursor") ? .on : .off
        showHint.state = defaults.bool(forKey: "hint") ? .on : .off
        copySaved.state = defaults.bool(forKey: "copySaved") ? .on : .off
        history.selectItem(withTag: defaults.integer(forKey: "limit"))
        shade.integerValue = min(100, max(0, defaults.integer(forKey: "shade")))
        shadeLabel.stringValue = "\(shade.integerValue)%"
        let font = defaults.string(forKey: "fontName") ?? ""
        fonts.selectItem(at: fonts.itemArray.firstIndex { ($0.representedObject as? String) == font } ?? 0)
        pattern.stringValue = defaults.string(forKey: "pattern") ?? Self.defaultPattern
        clientID.stringValue = defaults.string(forKey: "imgurID") ?? ""
        refreshLogin()
        refreshPaths()
    }

    private func makeWindow() {
        let size = NSSize(width: 560, height: 618)
        let win = window ?? NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        if window == nil { win.center() }
        window = win
        win.title = L("高级设置")
        win.isReleasedWhenClosed = false
        let page = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        page.material = .windowBackground
        win.contentView = page

        var sectionOffset: CGFloat = 0
        func place(_ view: NSView, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ h: CGFloat = 24) {
            view.removeFromSuperview()
            view.frame = NSRect(x: x, y: size.height - sectionOffset - y - h, width: width, height: h)
            page.addSubview(view)
        }
        func label(_ title: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, note: Bool = false) {
            let field = NSTextField(labelWithString: title)
            field.font = .systemFont(ofSize: note ? 11.5 : 13)
            field.textColor = note ? .secondaryLabelColor : .labelColor
            place(field, x, y, width, 19)
        }
        func group(_ title: String, _ symbol: String, _ top: CGFloat, _ height: CGFloat) {
            let glyph = NSImageView()
            glyph.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            glyph.contentTintColor = .controlAccentColor
            place(glyph, 23, top, 18, 18)
            let caption = NSTextField(labelWithString: title)
            caption.font = .systemFont(ofSize: 13, weight: .semibold)
            place(caption, 47, top, 180, 20)
            let card = NSBox()
            card.boxType = .custom
            card.cornerRadius = 13
            card.borderWidth = 0.6
            card.borderColor = .separatorColor
            card.fillColor = .controlBackgroundColor.withAlphaComponent(0.7)
            place(card, 20, top + 26, size.width - 40, height)
        }
        func button(_ title: String, _ action: Selector) -> NSButton {
            let control = NSButton(title: title, target: self, action: action)
            control.bezelStyle = .rounded
            return control
        }

        label(L("界面语言"), 24, 17, 109)
        language.removeAllItems()
        language.addItems(withTitles: AppLanguage.names)
        language.setAccessibilityLabel(L("界面语言"))
        language.target = self
        language.action = #selector(changeLanguage(_:))
        place(language, 132, 10, 276, 30)
        place(button(L("关于…"), #selector(openAbout)), 419, 9, 109, 32)
        sectionOffset = 42
        history.removeAllItems()
        fonts.removeAllItems()
        magnify.title = L("放大镜")
        includeCursor.title = L("截图时包含鼠标指针")
        showHint.title = L("显示框选提示")
        copySaved.title = L("保存时同时复制")
        login.title = L("登录 Mac 时自动启动")
        approval.title = L("在系统设置中允许…")
        group(L("截图与标注"), "viewfinder", 12, 114)
        for control in [magnify, includeCursor, showHint, copySaved, shade, history, fonts] as [NSControl] {
            control.target = self
            control.action = #selector(optionChanged(_:))
        }
        place(includeCursor, 36, 48, 177)
        place(showHint, 220, 48, 176)
        place(magnify, 405, 48, 119)
        label(L("选区外暗度"), 36, 86, 99)
        shade.isContinuous = true
        shade.setAccessibilityLabel(L("选区外暗度"))
        place(shade, 136, 81, 333)
        shadeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        shadeLabel.alignment = .right
        place(shadeLabel, 470, 86, 52, 18)
        label(L("标注字体"), 36, 120, 90)
        fonts.setAccessibilityLabel(L("标注字体"))
        fonts.addItem(withTitle: L("系统字体"))
        fonts.lastItem?.representedObject = ""
        for (face, title) in [
            ("KaitiSC-Regular", L("楷体")), ("STKaiti", L("华文楷体")),
            ("HanziPenSC-W3", L("翩翩体")), ("HannotateSC-W5", L("手札体")),
            ("XingkaiSC-Light", L("行楷")), ("PingFangSC-Medium", L("苹方")),
            ("Noteworthy-Light", "Noteworthy"), ("BradleyHandITCTT-Bold", "Bradley Hand"),
            ("ChalkboardSE-Regular", "Chalkboard"),
        ] {
            guard let font = NSFont(name: face, size: 14) else { continue }
            fonts.addItem(withTitle: title)
            fonts.lastItem?.representedObject = font.fontName
            fonts.lastItem?.attributedTitle = NSAttributedString(string: title, attributes: [.font: font])
        }
        place(fonts, 132, 114, 393, 29)

        group(L("保存与历史"), "folder", 168, 182)
        label(L("快速保存到"), 36, 211, 93)
        folder.lineBreakMode = .byTruncatingMiddle
        folder.font = .systemFont(ofSize: 12.5)
        place(folder, 137, 211, 200, 20)
        place(button(L("选择…"), #selector(chooseFolder)), 342, 204, 100, 31)
        place(button(L("默认"), #selector(resetFolder)), 442, 204, 86, 31)
        label(L("文件名模板"), 36, 248, 93)
        pattern.delegate = self
        pattern.placeholderString = Self.defaultPattern
        pattern.usesSingleLineMode = true
        pattern.setAccessibilityLabel(L("文件名模板"))
        pattern.toolTip = L("年 yyyy、月 MM、日 dd、时 HH、分 mm、秒 ss")
        place(pattern, 136, 244, 385, 25)
        preview.textColor = .secondaryLabelColor
        preview.font = .systemFont(ofSize: 11.5)
        preview.lineBreakMode = .byTruncatingMiddle
        place(preview, 137, 274, 384, 18)
        place(copySaved, 36, 302, 175)
        label(L("本机历史"), 254, 306, 75)
        history.setAccessibilityLabel(L("本机历史"))
        for count in [0, 10, 20, 50, 100] {
            history.addItem(withTitle: count == 0 ? L("不记录") : L("保留最近 %@ 张", String(count)))
            history.lastItem?.tag = count
        }
        place(history, 329, 299, 196, 30)
        label(L("开启后会在本机另存截图。关闭后停止记录，已有记录可在历史窗口清空。"), 36, 341, 491, note: true)

        group(L("启动与分享"), "switch.2", 392, 103)
        login.allowsMixedState = true
        login.target = self
        login.action = #selector(changeLogin)
        place(login, 36, 427, 263)
        approval.target = self
        approval.action = #selector(openLoginItems)
        place(approval, 309, 422, 216, 31)
        label(L("Imgur 客户端 ID"), 36, 465, 116)
        clientID.delegate = self
        clientID.placeholderString = L("选填，仅填写公开的 Client ID")
        clientID.setAccessibilityLabel(L("Imgur 客户端 ID"))
        clientID.usesSingleLineMode = true
        place(clientID, 158, 460, 363, 25)
        label(L("请勿填写密钥。手动上传后，任何持有公开链接的人都可查看截图。"), 36, 493, 494, note: true)

        label(L("更改会自动保存"), 23, 544, 276, note: true)
        place(button(L("工具与色盘…"), #selector(openTools)), 271, 534, 170, 32)
        let done = button(L("完成"), #selector(finish))
        done.keyEquivalent = "\r"
        place(done, 449, 534, 93, 32)
    }

    @objc private func changeLanguage(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard (0...3).contains(index) else { return }
        AppLanguage.select(index)
    }

    @objc private func openAbout() { onAbout?() }
    @objc private func openTools() { toolOptions.show() }
    @objc private func finish() { window?.performClose(nil) }

    @objc private func optionChanged(_ sender: NSControl) {
        if sender === magnify {
            defaults.set(magnify.state == .on, forKey: "magnify")
        } else if sender === includeCursor {
            defaults.set(includeCursor.state == .on, forKey: "cursor")
        } else if sender === showHint {
            defaults.set(showHint.state == .on, forKey: "hint")
        } else if sender === copySaved {
            defaults.set(copySaved.state == .on, forKey: "copySaved")
        } else if sender === shade {
            let value = Int(shade.doubleValue.rounded())
            shadeLabel.stringValue = "\(value)%"
            defaults.set(value, forKey: "shade")
        } else if sender === history {
            defaults.set(history.selectedTag(), forKey: "limit")
        } else if sender === fonts {
            defaults.set(fonts.selectedItem?.representedObject as? String ?? "", forKey: "fontName")
        }
        onChange?()
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField,
            (field.currentEditor() as? NSTextView)?.hasMarkedText() != true
        else { return }
        if field === pattern {
            defaults.set(pattern.stringValue, forKey: "pattern")
            refreshPaths()
        } else if field === clientID {
            defaults.set(clientID.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "imgurID")
        }
        onChange?()
    }

    private var folderURL: URL {
        if let path = defaults.string(forKey: "folder"), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let fm = FileManager.default
        return fm.urls(for: .picturesDirectory, in: .userDomainMask).first ?? fm.homeDirectoryForCurrentUser
    }

    private func refreshPaths() {
        let path = folderURL.path
        folder.stringValue = (path as NSString).abbreviatingWithTildeInPath
        folder.toolTip = path
        preview.stringValue = L("预览   %@.png", Self.suggestedName())
    }

    @objc private func chooseFolder() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.title = L("选择快速保存文件夹")
        panel.prompt = L("选择")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folderURL
        panel.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .OK, let url = panel.url else { return }
            self.defaults.set(url.path, forKey: "folder")
            self.refreshPaths()
            self.onChange?()
        }
    }

    @objc private func resetFolder() {
        defaults.set("", forKey: "folder")
        refreshPaths()
        onChange?()
    }

    @objc private func refreshLogin() {
        let state = SMAppService.mainApp.status
        login.state = state == .enabled ? .on : (state == .requiresApproval ? .mixed : .off)
        approval.isHidden = state != .requiresApproval
    }

    @objc private func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }

    @objc private func changeLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled, .requiresApproval: try service.unregister()
            default: try service.register()
            }
            onChange?()
        } catch {
            if let window {
                let alert = NSAlert()
                alert.messageText = L("无法更改登录项")
                alert.informativeText = error.localizedDescription
                alert.beginSheetModal(for: window)
            }
        }
        refreshLogin()
    }
}
