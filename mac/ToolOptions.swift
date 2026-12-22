import AppKit

/// Each editor reads these settings when it opens. Changes stay in the
/// controls until Apply, so closing the window also cancels a reset.
final class ToolOptions: NSObject, NSWindowDelegate {
    static var names: [String] { [
        L("选择与移动"), L("手账笔"), L("直线"), L("箭头"), L("矩形"), L("椭圆"), L("荧光笔"),
        L("手写编号"), L("实心遮挡"), L("马赛克"), L("模糊"), L("文字"), L("橡皮擦"),
    ] }
    private static let alphabet = Array("abcdefhijklmnopqrstuvwxyz")
    private static let defaultKeys = Array("spdarcmnfbute")
    private static let defaultColors: [UInt32] = [
        0xFF91B2, 0xFFAC86, 0xFFDA79, 0xB8DE89, 0x70DBC1, 0x80C8F8, 0x99A8FF, 0xCC9BFA,
        0xB67583, 0xBC866E, 0xB59C64, 0x8E9F77, 0x58988F, 0x648FAF, 0x747DA5, 0x967FA9,
    ]
    private static let keyMap = "tools.letters"
    private static let omitted = "tools.hidden"
    private static let colors = "tools.colors"

    static var keys: [Character] {
        guard let text = UserDefaults.standard.string(forKey: keyMap),
            text.count == defaultKeys.count, Set(text).count == defaultKeys.count,
            Set(text).isSubset(of: Set(alphabet))
        else { return defaultKeys }
        return Array(text)
    }

    static var hidden: Set<Int> {
        let stored = UserDefaults.standard.array(forKey: omitted) as? [Int] ?? []
        return Set(stored.filter { (1..<defaultKeys.count).contains($0) })
    }

    static var swatches: [UInt32] {
        guard let values = UserDefaults.standard.array(forKey: colors) as? [Int],
            values.count == defaultColors.count, values.allSatisfy({ (0...0xFFFFFF).contains($0) })
        else { return defaultColors }
        return values.map(UInt32.init)
    }

    private var window: NSWindow?
    private var checks = [NSButton]()
    private var menus = [NSPopUpButton]()
    private var wells = [NSColorWell]()
    private var letters = defaultKeys

    func show() {
        if window == nil { build() }
        if window?.isVisible != true {
            load(Self.keys, Self.hidden, Self.swatches)
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func reloadLanguage() {
        guard window != nil else { return }
        // Preserve unsaved edits, including the user's current custom colors.
        let hidden = Set(checks.indices.filter { checks[$0].state == .off })
        let swatches = wells.map { UInt32(rgb($0)) }
        for well in wells where well.isActive { well.deactivate() }
        checks.removeAll()
        menus.removeAll()
        wells.removeAll()
        build()
        load(letters, hidden, swatches)
    }

    private func build() {
        let bounds = NSRect(x: 0, y: 0, width: 546, height: 504)
        let win = window ?? NSWindow(
            contentRect: bounds, styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        if window == nil { win.center() }
        window = win
        win.title = L("工具与色盘")
        win.isReleasedWhenClosed = false
        win.delegate = self
        let page = NSVisualEffectView(frame: bounds)
        page.material = .windowBackground
        win.contentView = page

        func put(_ view: NSView, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            view.frame = NSRect(x: x, y: bounds.height - y - height, width: width, height: height)
            page.addSubview(view)
        }
        func label(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, note: Bool = false) {
            let label = NSTextField(labelWithString: value)
            label.font = note ? .systemFont(ofSize: 11.5) : .systemFont(ofSize: 13, weight: .semibold)
            label.textColor = note ? .secondaryLabelColor : .labelColor
            put(label, x, y, width, 20)
        }
        func card(_ y: CGFloat, _ height: CGFloat) {
            let box = NSBox()
            box.boxType = .custom
            box.cornerRadius = 13
            box.borderColor = .separatorColor
            box.borderWidth = 0.65
            box.fillColor = .controlBackgroundColor.withAlphaComponent(0.72)
            put(box, 20, y, 506, height)
        }

        label(L("工具栏与快捷键"), 23, 13, 147)
        label(L("取消勾选可隐藏按钮，仍可用快捷键选中。"), 172, 14, 352, note: true)
        card(40, 244)
        for (index, title) in Self.names.enumerated() {
            let x: CGFloat = index < 7 ? 37 : 293
            let y = 51 + CGFloat(index % 7) * 32
            let check = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            check.isEnabled = index != 0
            if index == 0 { check.toolTip = L("选择工具始终保留在工具栏") }
            put(check, x, y + 1, 141, 24)
            checks.append(check)
            let menu = NSPopUpButton()
            menu.addItems(withTitles: Self.alphabet.map { $0.uppercased() })
            menu.tag = index
            menu.setAccessibilityLabel(L("%@快捷键", title))
            menu.target = self
            menu.action = #selector(changeLetter(_:))
            put(menu, x + 143, y - 1, 78, 28)
            menus.append(menu)
        }
        label(L("G 保留用于画面取色"), 295, 248, 212, note: true)
        label(L("选择已分配的字母会交换两个工具的快捷键。"), 25, 294, 496, note: true)

        label(L("右键色盘"), 23, 324, 114)
        label(L("点击色块修改颜色。每行从左到右对应色盘从上到下。"), 138, 325, 385, note: true)
        card(351, 89)
        for (row, family) in [L("马卡龙"), L("莫兰迪")].enumerated() {
            let y = 362 + CGFloat(row) * 36
            label(family, 37, y + 6, 75)
            for column in 0..<8 {
                let well = NSColorWell()
                well.colorWellStyle = .minimal
                well.supportsAlpha = false
                well.setAccessibilityLabel(L("%@ 第 %@ 色", family, String(column + 1)))
                well.target = self
                well.action = #selector(updateHex(_:))
                put(well, 114 + CGFloat(column) * 51, y, 36, 30)
                wells.append(well)
            }
        }

        func button(_ title: String, _ action: Selector, _ x: CGFloat, _ width: CGFloat, key: String = "") {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            button.keyEquivalent = key
            put(button, x, 456, width, 32)
        }
        button(L("恢复默认"), #selector(reset), 17, 154)
        button(L("取消"), #selector(cancel), 347, 86, key: "\u{1b}")
        button(L("应用"), #selector(apply), 438, 91, key: "\r")
    }

    private func load(_ keys: [Character], _ hidden: Set<Int>, _ colors: [UInt32]) {
        letters = keys
        for (index, key) in keys.enumerated() {
            checks[index].state = hidden.contains(index) ? .off : .on
            menus[index].selectItem(withTitle: key.uppercased())
        }
        for (well, rgb) in zip(wells, colors) {
            well.deactivate()
            well.color = NSColor(
                srgbRed: CGFloat(rgb >> 16) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
            updateHex(well)
        }
    }

    @objc private func changeLetter(_ menu: NSPopUpButton) {
        let index = menu.tag
        guard Self.alphabet.indices.contains(menu.indexOfSelectedItem) else { return }
        let key = Self.alphabet[menu.indexOfSelectedItem]
        if let other = letters.firstIndex(of: key), index != other {
            letters[other] = letters[index]
            menus[other].selectItem(withTitle: letters[other].uppercased())
        }
        letters[index] = key
    }

    private func rgb(_ well: NSColorWell) -> Int {
        let c = well.color.usingColorSpace(.sRGB) ?? .black
        func component(_ x: CGFloat) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return (component(c.redComponent) << 16) | (component(c.greenComponent) << 8) | component(c.blueComponent)
    }

    @objc private func updateHex(_ well: NSColorWell) { well.toolTip = String(format: "#%06X", rgb(well)) }
    @objc private func reset() { load(Self.defaultKeys, [], Self.defaultColors) }
    @objc private func cancel() { window?.performClose(nil) }

    @objc private func apply() {
        let defaults = UserDefaults.standard
        defaults.set(String(letters), forKey: Self.keyMap)
        defaults.set(checks.indices.filter { $0 != 0 && checks[$0].state == .off }, forKey: Self.omitted)
        defaults.set(wells.map(rgb), forKey: Self.colors)
        window?.performClose(nil)
    }

    func windowWillClose(_ notification: Notification) {
        for well in wells where well.isActive { well.deactivate() }
    }
}
