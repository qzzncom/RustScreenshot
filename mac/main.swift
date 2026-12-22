import AppKit
import ScreenCaptureKit
import ServiceManagement
import UniformTypeIdentifiers
import Vision

func diagnostic(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }

let application = NSApplication.shared
let owner = AppController()
application.setActivationPolicy(.accessory)
application.delegate = owner
application.run()

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let defaults = UserDefaults.standard
    let preferences = ExtraPreferences()
    let about = AboutController()
    private var language = AppLanguage.current
    var console: NSWindow?
    var status: NSStatusItem?
    var capture: CapturePanel?
    var busy = false
    var cli: CaptureCLI?
    let nativePicker = NativePicker()
    var fromPicture = false
    var statusMenu = NSMenu()
    let library = ClipLibrary()
    lazy var hotKey = HotKey { [weak self] in self?.command(1) }
    var ink: [Int] {
        get {
            (defaults.array(forKey: "ink") as? [Int]).flatMap { a in
                guard a.count == 4, (1...32).contains(a[0]), a.dropFirst().allSatisfy({ (0...100).contains($0) }) else {
                    return nil
                }
                return a
            } ?? [2, 0, 0, 46]
        }
        set { defaults.set(newValue, forKey: "ink") }
    }
    var currentRGB: UInt32 {
        get { (defaults.object(forKey: "rgb") as? NSNumber)?.uint32Value ?? 0x747DA5 }
        set { defaults.set(newValue, forKey: "rgb") }
    }
    var allowed: Bool { CGPreflightScreenCaptureAccess() }
    var isCLI: Bool { cli != nil && cli?.command != "config" }
    var lastRegion: CGRect? { defaults.string(forKey: "lastRegion").map { NSRectFromString($0) } }
    var sharePicker: NSSharingServicePicker?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = Array(CommandLine.arguments.dropFirst())
        do { cli = try CaptureCLI.parse(arguments) } catch {
            diagnostic(error.localizedDescription)
            exit(2)
        }
        library.onOpen = { [weak self] image, scale in self?.importImage(image, scale) }
        preferences.onAbout = { [weak self] in self?.about.show() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(changeLanguage), name: .appLanguageChanged, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(changeLanguage), name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        preferences.onChange = { [weak self] in self?.syncConsole() }
        makeMainMenu()
        if isCLI {
            guard allowed else {
                diagnostic(L("缺少屏幕录制权限。请在系统设置中允许当前启动应用截取屏幕。"))
                exit(3)
            }
            captureStart(cli?.command == "gui" ? 1 : 2, delay: cli?.delay ?? 0)
            return
        }
        #if TESTING
            if arguments.first == "--jp-selftest", arguments.count == 2 {
                DispatchQueue.main.async { self.selfTest(URL(fileURLWithPath: arguments[1])) }
                return
            }
        #endif
        if let id = Bundle.main.bundleIdentifier,
            let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: {
                $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
            })
        {
            if let url = other.bundleURL { NSWorkspace.shared.open(url) }
            exit(0)
        }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status?.button?.image = NSImage(systemSymbolName: "viewfinder.circle", accessibilityDescription: L("截屏pro 2.0"))
        status?.button?.toolTip = L("截屏pro 2.0")
        statusMenu.delegate = self
        status?.menu = statusMenu
        let wanted = defaults.integer(forKey: "hotkey")
        if !hotKey.set(wanted) { alert(L("区域截图快捷键已被占用"), L("请在控制台选择其他组合键。")) }
        if arguments.first != "--jp-quiet"
            && (SMAppService.mainApp.status != .enabled || !allowed || !defaults.bool(forKey: "introduced")
                || cli?.command == "config")
        {
            defaults.set(true, forKey: "introduced")
            showConsole()
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if capture == nil { showConsole() }
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        console?.contentView = nil
        jp_shell_close()
    }
    func applicationDidBecomeActive(_ notification: Notification) { syncConsole() }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if capture != nil { closeCapture() }
    }
    func makeMainMenu() {
        let bar = NSMenu()
        let app = NSMenu()
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app
        app.addItem(withTitle: L("关于截屏pro 2.0"), action: #selector(openAbout), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: L("退出截屏pro 2.0"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: L("编辑"))
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        for (title, key, method) in [
            (L("撤销"), "z", "undo:"), (L("重做"), "Z", "redo:"), (L("剪切"), "x", "cut:"), (L("复制"), "c", "copy:"),
            (L("粘贴"), "v", "paste:"), (L("全选"), "a", "selectAll:"),
        ] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(method), keyEquivalent: key)
        }
        NSApp.mainMenu = bar
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        menu.removeAllItems()
        func item(_ label: String, _ tag: Int, _ symbol: String = "") {
            let m = menu.addItem(withTitle: label, action: #selector(statusAction(_:)), keyEquivalent: "")
            m.target = self
            m.tag = tag
            m.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        item(L("截屏pro 2.0   ·   控制台"), 0, "viewfinder.circle")
        menu.addItem(.separator())
        item(L("截取区域        %@", HotKey.names[hotKey.active]), 1, "viewfinder")
        item(L("通过系统选择窗口或屏幕…"), 46, "macwindow")
        item(L("全屏截图"), 2, "rectangle.dashed")
        item(L("延迟 3 秒"), 3, "timer")
        item(L("延迟 5 秒"), 40, "timer")
        item(L("延迟 10 秒"), 41, "timer")
        if lastRegion != nil { item(L("上次选区"), 42, "selection.pin.in.out") }
        if NSScreen.screens.count > 1 {
            for (index, screen) in NSScreen.screens.enumerated() {
                item(L("截取 %@", screen.localizedName), 100 + index, "display")
            }
            item(L("复制所有显示器"), 43, "rectangle.on.rectangle")
        }
        menu.addItem(.separator())
        item(L("打开图片…"), 4, "photo")
        item(L("从剪贴板导入"), 5, "doc.on.clipboard")
        item(L("截图历史"), 6, "clock")
        item(L("收起全部贴图"), 44, "pin.slash")
        menu.addItem(.separator())
        item(L("关于截屏pro 2.0"), 47, "info.circle")
        let group = menu.addItem(withTitle: L("语言"), action: nil, keyEquivalent: "")
        group.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        let choices = NSMenu()
        for (index, title) in AppLanguage.names.enumerated() {
            let choice = choices.addItem(withTitle: title, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            choice.tag = index
            choice.target = self
            choice.state = AppLanguage.selection == index ? .on : .off
        }
        group.submenu = choices
        item(L("更多设置…"), 8, "gearshape")
        item(L("键盘与鼠标操作"), 45, "keyboard")
        if !allowed { item(L("开启录屏权限…"), 7, "lock") }
        menu.addItem(.separator())
        item(L("退出截屏pro 2.0"), 99, "power")
    }
    @objc func statusAction(_ item: NSMenuItem) { command(item.tag) }
    func alert(_ message: String, _ detail: String = "") {
        let box = NSAlert()
        box.messageText = message
        box.informativeText = detail
        box.addButton(withTitle: L("好"))
        NSApp.activate(ignoringOtherApps: true)
        box.runModal()
    }
    func requestAccess() {
        if allowed {
            alert(L("已允许截图"), L("使用 %@ 或在菜单栏选择「截取区域」。", HotKey.names[hotKey.active]))
            return
        }
        let requested = defaults.bool(forKey: "requested")
        defaults.set(true, forKey: "requested")
        if !requested && CGRequestScreenCaptureAccess() {
            syncConsole()
            return
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc func openAbout() { about.show() }
    @objc func selectLanguage(_ item: NSMenuItem) { AppLanguage.select(item.tag) }
    @objc func changeLanguage() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.language != AppLanguage.current {
                self.language = AppLanguage.current
                self.makeMainMenu()
                self.status?.button?.toolTip = L("截屏pro 2.0")
                self.status?.button?.setAccessibilityLabel(L("截屏pro 2.0"))
                if let panel = self.console {
                    panel.contentView = nil
                    jp_shell_close()
                    self.attachConsole(to: panel)
                }
                self.library.reloadLanguage()
                self.about.reloadLanguage()
            }
            self.preferences.reloadLanguage()
        }
    }
    private func attachConsole(to panel: NSWindow) {
        let pref = ink
        let view = jp_shell_open(
            { tag, value in
                DispatchQueue.main.async { owner.command(Int(tag), Int(value)) }
            }, Int32(hotKey.active), Int32(pref[1]), Int32(pref[2]), Int32(pref[3]), allowed ? 1 : 0,
            Int32(AppLanguage.current))
        guard let view else {
            alert(L("无法初始化 NSH 控制台"))
            return
        }
        panel.title = L("截屏pro 2.0")
        panel.contentView = Unmanaged<NSView>.fromOpaque(view).takeUnretainedValue()
    }
    func showConsole() {
        if console == nil {
            let panel = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 680, height: 560),
                styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            attachConsole(to: panel)
            panel.center()
            panel.delegate = self
            console = panel
        }
        syncConsole()
        NSApp.activate(ignoringOtherApps: true)
        console?.makeKeyAndOrderFront(nil)
    }
    func syncConsole() {
        guard console != nil else { return }
        let p = ink
        jp_shell_update(Int32(hotKey.active), Int32(p[1]), Int32(p[2]), Int32(p[3]), allowed ? 1 : 0)
    }
    func command(_ id: Int, _ value: Int = 0) {
        if capture != nil && id == 1 { return }
        switch id {
        case 0: showConsole()
        case 1, 2, 3, 40...43, 100...:
            guard allowed else {
                choosePermission()
                return
            }
            captureStart(id, delay: [3: 3.0, 40: 5.0, 41: 10.0][id] ?? 0)
        case 4:
            let picker = NSOpenPanel()
            picker.allowedContentTypes = [.image]
            NSApp.activate(ignoringOtherApps: true)
            guard picker.runModal() == .OK, let url = picker.url else { return }
            guard let file = CGImageSourceCreateWithURL(url as CFURL, nil),
                let img = CGImageSourceCreateThumbnailAtIndex(
                    file, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 40000,
                    ] as CFDictionary)
            else {
                alert(L("无法打开图片"))
                return
            }
            importImage(img, 1)
        case 5:
            guard let image = NSImage(pasteboard: .general),
                let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else {
                alert(L("剪贴板中没有图片"))
                return
            }
            importImage(cg, 1)
        case 6: library.showHistory()
        case 7: requestAccess()
        case 8: preferences.show()
        case 10:
            if value == 4 && hotKey.active != 4 {
                let confirm = NSAlert()
                confirm.messageText = L("使用单独的 F7？")
                confirm.informativeText = L("旧版截屏pro 也使用 F7。请先退出旧版再切换，或保留 ⌥ F7 让两个版本并行使用。")
                confirm.addButton(withTitle: L("保留当前组合键"))
                confirm.addButton(withTitle: L("使用 F7"))
                guard confirm.runModal() == .alertSecondButtonReturn else {
                    syncConsole()
                    return
                }
            }
            if hotKey.set(value) {
                defaults.set(value, forKey: "hotkey")
            } else {
                alert(L("该快捷键已被占用"), L("已保留原先的快捷键，请换一个组合。"))
            }
            syncConsole()
        case 11...13: ink[id - 10] = min(100, max(0, value))
        case 14:
            ink = [ink[0], 0, 0, 46]
            syncConsole()
        case 44: library.closeAllPins()
        case 45:
            alert(
                L("默认快捷键与鼠标操作"),
                L(
                    "拖动框选，单击选择窗口，⌘A 全屏。选择工具下拖动可移动选区或标注。按住 ⌥ 重新框选，方向键微调，⇧ 加方向键缩放选区。\n\nP 手账笔　D 直线　A 箭头　R 矩形　C 椭圆\nM 荧光笔　N 编号　T 文字　S 移动　E 橡皮\nF 遮挡　B 马赛克　U 模糊　G 从画面取色\n\n移动工具下双击文字或编号即可修改。可在更多设置中自定义工具和色盘。\n右键换色，滚轮调粗细，空格调透明度。⇧ 约束角度或画正圆。Tab 隐藏工具。⌘Z 撤销，⇧⌘Z 重做。\n\n⌘C 或回车复制　⌘S 保存　⌘P 贴图　Esc 退出"
                ))
        case 46: chooseCapture()
        case 47: about.show()
        case 99: NSApp.terminate(nil)
        default: break
        }
    }
}
