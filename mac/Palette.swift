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
    private static var swatches: [[UInt32]] {
        let colors = ToolOptions.swatches
        return [Array(colors.prefix(8)), Array(colors.suffix(8))]
    }

    init(color: UInt32, pick: @escaping (UInt32) -> Void, custom: @escaping () -> Void) {
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 240))
        let face = InkSurface.make(in: self, frame: bounds, radius: 120)
        let names = [L("莓果"), L("蜜桃"), L("奶黄"), L("青梨"), L("薄荷"), L("湖蓝"), L("蓝莓"), L("香芋")]
        let families = [L("马卡龙"), L("莫兰迪")]
        let colors = Self.swatches
        let titles = families.map { family in names.map { family + " · " + $0 } }
        let pickerTitle = L("自定义颜色")
        // Pick a single font for all wheel labels so hovering never shifts the typography.
        let captions = titles.flatMap { $0 } + [pickerTitle, L("自定义")]
        let fontSize =
            stride(from: CGFloat(16), through: 12, by: -0.5).first { size in
                let font = NSFont.systemFont(ofSize: size, weight: .semibold)
                return captions.allSatisfy { $0.size(withAttributes: [.font: font]).width <= 138 }
            } ?? 12
        face.label(
            L("‹  马卡龙     莫兰迪  ›"), NSRect(x: 46, y: 86, width: 148, height: 17),
            weight: .medium, size: 11, alpha: 0.75, alignment: .center)
        let name = face.label(
            L("自定义"), NSRect(x: 48, y: 109, width: 144, height: 24),
            weight: .semibold, size: fontSize, alignment: .center)
        let hex = face.label(
            "", NSRect(x: 48, y: 137, width: 144, height: 19),
            alpha: 0.9, alignment: .center)
        hex.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        var initial = L("自定义")
        for (side, tones) in colors.enumerated() {
            if let index = tones.firstIndex(of: color) {
                initial = titles[side][index]
            }
        }
        func describe(_ title: String, _ rgb: UInt32) {
            name.stringValue = title
            hex.stringValue = String(format: "#%06X", rgb)
        }
        describe(initial, color)

        // The same hue is mirrored on the two sides. The top position opens NSColorPanel.
        let picker = InkButton(pickerTitle, symbol: "eyedropper", palette: true, activate: custom)
        picker.frame = NSRect(x: 103, y: 5, width: 34, height: 34)
        picker.selectedInk = initial == L("自定义")
        picker.hover = { active in describe(active ? pickerTitle : initial, color) }
        face.addSubview(picker)
        for (side, tones) in colors.enumerated() {
            for (index, value) in tones.enumerated() {
                let angle = CGFloat(index + 1) * 2 * CGFloat.pi / 17
                let x = 120 + (side == 0 ? -98 : 98) * sin(angle)
                let y = 120 - 98 * cos(angle)
                let title = titles[side][index]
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
    private static let defaults = InkSettings.initial

    init(change: @escaping (Int, Int) -> Void) {
        self.change = change
        let labels = [L("粗细"), L("线条"), L("编号"), L("荧光笔"), L("铅笔平滑度")]
        let footer = L("空格收起    ·    滚轮调粗细    ·    右键换色")
        let transparency = L("透明度")
        let range = L("0% 不透明     100% 全透明")
        let title = L("标记设置")
        let resetTitle = L("恢复默认")
        func width(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> CGFloat {
            ceil(text.size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width) + 4
        }
        let labelWidth = max(42, labels.map { width($0, 13, .medium) }.max() ?? 0)
        let headingWidth = width(transparency, 13, .semibold)
        let resetWidth = max(66, width(resetTitle, 12, .medium) + 8)
        let panelWidth = max(
            232 + labelWidth, width(footer, 11) + 32,
            headingWidth + width(range, 11) + 48, width(title, 15, .semibold) + resetWidth + 44)
        super.init(frame: NSRect(x: 0, y: 0, width: panelWidth, height: 298))
        let face = InkSurface.make(in: self, frame: bounds, radius: 22)
        face.label(
            title, NSRect(x: 18, y: 15, width: panelWidth - resetWidth - 44, height: 23), weight: .semibold, size: 15)
        let reset = NSButton(title: resetTitle, target: self, action: #selector(resetDefaults))
        reset.isBordered = false
        reset.refusesFirstResponder = true
        reset.focusRingType = .none
        reset.font = .systemFont(ofSize: 12, weight: .medium)
        reset.contentTintColor = .white
        reset.frame = NSRect(x: panelWidth - resetWidth - 13, y: 11, width: resetWidth, height: 27)
        face.addSubview(reset)
        face.separator(y: 114)
        face.label(transparency, NSRect(x: 18, y: 127, width: headingWidth, height: 20), weight: .semibold, size: 13)
        face.label(
            range, NSRect(x: headingWidth + 30, y: 129, width: panelWidth - headingWidth - 48, height: 18),
            size: 11, alpha: 0.76, alignment: .right)

        let starts: [CGFloat] = [46, 155, 189, 223, 80]
        for (id, y) in starts.enumerated() {
            face.label(labels[id], NSRect(x: 18, y: y + 2, width: labelWidth, height: 20), weight: .medium, size: 13)
            let slider = NSSlider(
                value: Double(Self.defaults[id]), minValue: id == 0 ? 1 : 0,
                maxValue: id == 0 ? 32 : 100, target: self, action: #selector(slide(_:)))
            slider.tag = id
            slider.setAccessibilityLabel((1...3).contains(id) ? L("%@透明度", labels[id]) : labels[id])
            if id == 4 { slider.toolTip = L("0% 保留原始笔迹，数值越高越平滑") }
            slider.isContinuous = true
            slider.refusesFirstResponder = true
            slider.focusRingType = .none
            slider.trackFillColor = NSColor(white: 0.93, alpha: 1)
            slider.frame = NSRect(x: labelWidth + 23, y: y, width: panelWidth - labelWidth - 87, height: 23)
            face.addSubview(slider)
            sliders.append(slider)
            let value = face.label("", NSRect(x: panelWidth - 64, y: y + 3, width: 46, height: 20), alignment: .right)
            value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            readouts.append(value)
            refresh(id)
        }
        face.separator(y: 258)
        face.label(
            footer, NSRect(x: 8, y: 270, width: panelWidth - 16, height: 18),
            size: 11, alpha: 0.78, alignment: .center)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func update(size: Int, lines: Int, numbers: Int, marker: Int, smoothing: Int) {
        for (i, value) in [size, lines, numbers, marker, smoothing].enumerated() {
            if sliders[i].integerValue != value { sliders[i].integerValue = value }
            refresh(i)
        }
    }

    private func refresh(_ id: Int) {
        readouts[id].stringValue = String(sliders[id].integerValue) + (id == 0 ? "" : "%")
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
