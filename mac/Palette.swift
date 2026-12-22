import AppKit

extension InkSurface {
    @discardableResult
    fileprivate func label(
        _ title: String, _ frame: NSRect, weight: NSFont.Weight = .regular,
        size: CGFloat = 12, alpha: CGFloat = 1, alignment: NSTextAlignment = .left
    ) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.alignment = alignment
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = NSColor.white.withAlphaComponent(alpha)
        label.frame = frame
        addSubview(label)
        return label
    }

    fileprivate func separator(y: CGFloat) {
        let line = NSBox(frame: NSRect(x: 18, y: y, width: bounds.width - 36, height: 1))
        line.boxType = .separator
        addSubview(line)
    }
}

final class InkWheel: NSView {
    override var isFlipped: Bool { true }
    private static let names = ["莓果", "蜜桃", "奶黄", "青梨", "薄荷", "湖蓝", "蓝莓", "香芋"]
    private static let families = ["马卡龙", "莫兰迪"]
    private static var swatches: [[UInt32]] {
        let colors = ToolOptions.swatches
        return [Array(colors.prefix(8)), Array(colors.suffix(8))]
    }

    init(color: UInt32, pick: @escaping (UInt32) -> Void, custom: @escaping () -> Void) {
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 240))
        let face = InkSurface.make(in: self, frame: bounds, radius: 120)
        face.label(
            "‹  马卡龙     莫兰迪  ›", NSRect(x: 46, y: 86, width: 148, height: 17),
            weight: .medium, size: 11, alpha: 0.75, alignment: .center)
        let name = face.label(
            "自定义", NSRect(x: 48, y: 109, width: 144, height: 24),
            weight: .semibold, size: 16, alignment: .center)
        let hex = face.label(
            "", NSRect(x: 48, y: 137, width: 144, height: 19),
            alpha: 0.9, alignment: .center)
        hex.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        var initial = "自定义"
        for (side, tones) in Self.swatches.enumerated() {
            if let index = tones.firstIndex(of: color) {
                initial = Self.families[side] + " · " + Self.names[index]
            }
        }
        func describe(_ title: String, _ rgb: UInt32) {
            name.stringValue = title
            hex.stringValue = String(format: "#%06X", rgb)
        }
        describe(initial, color)

        // The same hue is mirrored on the two sides. The top position opens NSColorPanel.
        let picker = InkButton("自定义颜色", symbol: "eyedropper", palette: true, activate: custom)
        picker.frame = NSRect(x: 103, y: 5, width: 34, height: 34)
        picker.selectedInk = initial == "自定义"
        picker.hover = { active in describe(active ? "自定义颜色" : initial, color) }
        face.addSubview(picker)
        for (side, tones) in Self.swatches.enumerated() {
            for (index, value) in tones.enumerated() {
                let angle = CGFloat(index + 1) * 2 * CGFloat.pi / 17
                let x = 120 + (side == 0 ? -98 : 98) * sin(angle)
                let y = 120 - 98 * cos(angle)
                let title = Self.families[side] + " · " + Self.names[index]
                let button = InkButton(title, symbol: nil, palette: true) { pick(value) }
                button.frame = NSRect(x: x.rounded() - 17, y: y.rounded() - 17, width: 34, height: 34)
                button.swatch = value
                button.selectedInk = value == color
                button.hover = { active in describe(active ? title : initial, active ? value : color) }
                face.addSubview(button)
            }
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard hypot(local.x - bounds.midX, local.y - bounds.midY) <= bounds.midX else { return nil }
        return super.hitTest(point)
    }
}

final class InkInspector: NSView {
    override var isFlipped: Bool { true }
    private let change: (Int, Int) -> Void
    private var sliders = [NSSlider]()
    private var readouts = [NSTextField]()
    private static let defaults = [2, 0, 0, 46]

    init(change: @escaping (Int, Int) -> Void) {
        self.change = change
        super.init(frame: NSRect(x: 0, y: 0, width: 274, height: 264))
        let face = InkSurface.make(in: self, frame: bounds, radius: 22)
        face.label("标记设置", NSRect(x: 18, y: 15, width: 120, height: 23), weight: .semibold, size: 15)
        let reset = NSButton(title: "恢复默认", target: self, action: #selector(resetDefaults))
        reset.isBordered = false
        reset.refusesFirstResponder = true
        reset.focusRingType = .none
        reset.font = .systemFont(ofSize: 12, weight: .medium)
        reset.contentTintColor = .white
        reset.frame = NSRect(x: 195, y: 11, width: 66, height: 27)
        face.addSubview(reset)
        face.separator(y: 80)
        face.label("透明度", NSRect(x: 18, y: 93, width: 70, height: 20), weight: .semibold, size: 13)
        face.label(
            "0% 不透明     100% 全透明", NSRect(x: 96, y: 95, width: 160, height: 18),
            size: 11, alpha: 0.76, alignment: .right)

        let labels = ["粗细", "线条", "编号", "荧光笔"]
        let starts: [CGFloat] = [46, 121, 155, 189]
        for (id, y) in starts.enumerated() {
            face.label(labels[id], NSRect(x: 18, y: y + 2, width: 42, height: 20), weight: .medium, size: 13)
            let slider = NSSlider(
                value: Double(Self.defaults[id]), minValue: id == 0 ? 1 : 0,
                maxValue: id == 0 ? 32 : 100, target: self, action: #selector(slide(_:)))
            slider.tag = id
            slider.setAccessibilityLabel(labels[id] + (id == 0 ? "" : "透明度"))
            slider.isContinuous = true
            slider.refusesFirstResponder = true
            slider.focusRingType = .none
            slider.trackFillColor = NSColor(white: 0.93, alpha: 1)
            slider.frame = NSRect(x: 65, y: y, width: 145, height: 23)
            face.addSubview(slider)
            sliders.append(slider)
            let value = face.label("", NSRect(x: 210, y: y + 3, width: 46, height: 20), alignment: .right)
            value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            readouts.append(value)
            refresh(id)
        }
        face.separator(y: 224)
        face.label(
            "空格收起    ·    滚轮调粗细    ·    右键换色", NSRect(x: 8, y: 236, width: 258, height: 18),
            size: 11, alpha: 0.78, alignment: .center)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func update(size: Int, lines: Int, numbers: Int, marker: Int) {
        for (i, value) in [size, lines, numbers, marker].enumerated() {
            if sliders[i].integerValue != value { sliders[i].integerValue = value }
            refresh(i)
        }
    }

    private func refresh(_ id: Int) {
        readouts[id].stringValue = "\(sliders[id].integerValue)" + (id == 0 ? "" : "%")
    }

    @objc private func slide(_ sender: NSSlider) {
        let id = sender.tag
        let value = Int(sender.doubleValue.rounded())
        if sender.integerValue != value { sender.integerValue = value }
        let previous = readouts[id].stringValue
        refresh(id)
        if readouts[id].stringValue != previous { change(id, value) }
    }

    @objc private func resetDefaults() {
        for (i, value) in Self.defaults.enumerated() {
            sliders[i].integerValue = value
            refresh(i)
            change(i, value)
        }
    }
}
