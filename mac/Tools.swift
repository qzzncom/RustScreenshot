import AppKit

// Keep the annotation canvas as first responder while operating any floating control.
final class InkSurface: NSView {
    override var isFlipped: Bool { true }

    static func make(in host: NSView, frame: NSRect, radius: CGFloat, interactive: Bool = false) -> InkSurface {
        let body = InkSurface(frame: NSRect(origin: .zero, size: frame.size))
        body.autoresizingMask = [.width, .height]
        let plate: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.cornerRadius = radius
            glass.tintColor = NSColor(srgbRed: 0.23, green: 0.235, blue: 0.25, alpha: 0.34)
            #if compiler(>=6.4)
                if #available(macOS 27.0, *) { glass.effectIsInteractive = interactive }
            #endif
            glass.contentView = body
            plate = glass
        } else {
            let frosted = NSVisualEffectView(frame: frame)
            frosted.blendingMode = .withinWindow
            frosted.material = .hudWindow
            frosted.state = .active
            frosted.wantsLayer = true
            frosted.layer?.cornerRadius = radius
            frosted.layer?.masksToBounds = true
            frosted.layer?.borderWidth = 0.75
            frosted.layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
            frosted.addSubview(body)
            plate = frosted
        }
        plate.appearance = NSAppearance(named: .darkAqua)
        host.addSubview(plate)
        return body
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
}

extension NSColor {
    convenience init(inkRGB value: UInt32) {
        self.init(
            srgbRed: CGFloat((value >> 16) & 255) / 255,
            green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

// A real NSButton keeps the normal AppKit click tracking, VoiceOver and tooltip behavior.
final class InkButton: NSButton {
    var swatch: UInt32? { didSet { if oldValue != swatch { needsDisplay = true } } }
    var selectedInk = false {
        didSet {
            if selectedInk != oldValue {
                setAccessibilityValue(selectedInk ? L("已选择") : "")
                needsDisplay = true
            }
        }
    }
    var hover: ((Bool) -> Void)?
    private var tracking: NSTrackingArea?
    private var hovered = false
    private let activate: () -> Void
    private let palette: Bool

    init(_ title: String, symbol: String?, palette: Bool = false, activate: @escaping () -> Void) {
        self.activate = activate
        self.palette = palette
        super.init(frame: .zero)
        self.title = ""
        self.toolTip = title
        self.setAccessibilityLabel(title)
        isBordered = false
        refusesFirstResponder = true
        focusRingType = .none
        imagePosition = .imageOnly
        setButtonType(.momentaryChange)
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
                .withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
            contentTintColor = .white
        }
        target = self
        action = #selector(clicked)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    @objc private func clicked() { activate() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
            owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        hover?(true)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        hover?(false)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        func circle(_ diameter: CGFloat) -> NSBezierPath {
            NSBezierPath(
                ovalIn: NSRect(
                    x: center.x - diameter / 2, y: center.y - diameter / 2,
                    width: diameter, height: diameter))
        }
        let activeHover = hovered && isEnabled
        if !palette || swatch == nil {
            let strength: CGFloat = isHighlighted ? 0.33 : (activeHover ? 0.22 : (selectedInk ? 0.16 : 0))
            if strength > 0 {
                NSColor.white.withAlphaComponent(strength).setFill()
                circle(min(32, bounds.width)).fill()
            }
        }
        if let swatch {
            let dot = circle(palette ? (activeHover ? 27 : 24) : 18)
            NSColor(inkRGB: swatch).setFill()
            dot.fill()
            NSColor.white.withAlphaComponent(palette ? 0.27 : 0.76).setStroke()
            dot.lineWidth = 1
            dot.stroke()
        } else {
            super.draw(dirtyRect)
        }
        if selectedInk {
            NSColor.white.set()
            if palette {
                let outline = circle(30)
                outline.lineWidth = 2
                outline.stroke()
            } else {
                NSBezierPath(
                    ovalIn: NSRect(
                        x: center.x - 1.75, y: bounds.maxY - 6.5,
                        width: 3.5, height: 3.5)
                ).fill()
            }
        }
    }
}

final class ToolStrip: NSView {
    override var isFlipped: Bool { true }
    private var controls = [Int: InkButton]()
    private let groups = [[0, 1, 2, 3, 4, 5, 6, 7], [8, 9, 10, 11, 12], [13, 14], [15, 16], [17, 18, 19, 21, 20]]
        .map { $0.filter { !ToolOptions.hidden.contains($0) } }.filter { !$0.isEmpty }
    private var layoutWidth: CGFloat = 0
    private static var tools: [(String, String?)] {
        [
            (L("选择与移动"), "cursorarrow"), (L("手账笔"), "pencil.and.scribble"), (L("直线"), "line.diagonal"),
            (L("箭头"), "arrow.up.right"), (L("矩形"), "rectangle"), (L("椭圆"), "oval"),
            (L("荧光笔"), "highlighter"), (L("手写编号"), "1.circle"), (L("实心遮挡"), "rectangle.fill"),
            (L("马赛克"), "square.grid.3x3.fill"), (L("模糊"), "drop.halffull"), (L("文字"), "text.cursor"),
            (L("橡皮擦"), "eraser"), (L("切换颜色（右键）"), nil), (L("标记设置（空格）"), "slider.horizontal.3"),
            (L("撤销（⌘ Z）"), "arrow.uturn.backward"), (L("重做（⇧ ⌘ Z）"), "arrow.uturn.forward"),
            (L("贴在屏幕上"), "pin"), (L("保存（⌘ S）"), "square.and.arrow.down"),
            (L("复制（⌘ C）"), "doc.on.doc"), (L("取消（Esc）"), "xmark"), (L("更多"), "ellipsis"),
        ]
    }

    init(action: @escaping (Int) -> Void) {
        super.init(frame: .zero)
        let keys = ToolOptions.keys.map { $0.uppercased() }
        for (id, info) in Self.tools.enumerated() {
            let tip = id < keys.count ? L("%@（%@）", info.0, keys[id]) : info.0
            let button = InkButton(tip, symbol: info.1) { action(id) }
            button.tag = id
            controls[id] = button
        }
        update(tool: 0, color: 0x747DA5, canUndo: false, canRedo: false)
        fit(maxWidth: 1000)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func update(tool: Int, color: UInt32, canUndo: Bool, canRedo: Bool) {
        for id in 0...12 { controls[id]?.selectedInk = id == tool }
        controls[13]?.swatch = color
        controls[15]?.isEnabled = canUndo
        controls[16]?.isEnabled = canRedo
    }

    // Retain every command on smaller displays. Prefer compact spacing before a second row.
    func fit(maxWidth: CGFloat) {
        let limit = max(40, floor(maxWidth))
        guard limit != layoutWidth else { return }
        layoutWidth = limit
        let gap: CGFloat = 6
        let padding: CGFloat = 5
        let height: CGFloat = 46
        let overhead = CGFloat(groups.count) * (2 * padding + gap) - gap
        let compact = floor((limit - overhead) / CGFloat(groups.flatMap { $0 }.count))
        let slot = compact >= 28 ? min(34, compact) : min(32, limit - 2 * padding)
        let capacity = max(1, Int((limit - 2 * padding) / slot))
        var frames = [([Int], NSRect)]()
        var x: CGFloat = 0
        var y: CGFloat = 0
        var width: CGFloat = 0
        for group in groups {
            for start in stride(from: 0, to: group.count, by: capacity) {
                let ids = Array(group[start..<min(start + capacity, group.count)])
                let span = CGFloat(ids.count) * slot + 2 * padding
                if x + span > limit {
                    y += height + gap
                    x = 0
                }
                frames.append((ids, NSRect(x: x, y: y, width: span, height: height)))
                x += span
                width = max(x, width)
                x += gap
            }
        }
        if subviews.map({ $0.frame }) == frames.map({ $0.1 }) { return }
        for control in controls.values { control.removeFromSuperview() }
        for surface in subviews { surface.removeFromSuperview() }
        setFrameSize(NSSize(width: width, height: y + height))
        for (ids, rect) in frames {
            let surface = InkSurface.make(in: self, frame: rect, radius: height / 2, interactive: true)
            for (index, id) in ids.enumerated() {
                guard let control = controls[id] else { continue }
                control.frame = NSRect(
                    x: padding + CGFloat(index) * slot, y: padding,
                    width: slot, height: height - 2 * padding)
                surface.addSubview(control)
            }
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}
