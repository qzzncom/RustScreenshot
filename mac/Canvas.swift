import AppKit

extension CGFloat {
    func clamped(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat { Swift.max(lo, Swift.min(hi, self)) }
}

final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    init(screen: NSScreen, canvas: Canvas) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        contentView = canvas
        setFrame(screen.frame, display: true)
        makeFirstResponder(canvas)
    }
    override func cancelOperation(_ sender: Any?) { (contentView as? Canvas)?.escape() }
}

final class Canvas: NSView, NSTextFieldDelegate {
    let document: Document
    var h: UnsafeMutableRawPointer { document.handle }
    var area: NSRect
    var region: NSRect = .zero
    var values: [Int]
    var color: UInt32
    var tool = 0
    var action: ((Int, Canvas) -> Void)?
    var modified: (([Int], UInt32) -> Void)?
    var overlayShade: CGFloat = 0.56
    var showHint = true
    var rememberLast: NSRect?
    var windows = [NSRect]()
    var image: CGImage?
    var changed = false
    var anchor = NSPoint.zero
    var original = NSRect.zero
    var pointer = NSPoint.zero
    var sampleMode = false
    var promptsMagnifier = false
    var hiddenControls = false
    var wheel: InkWheel?
    var textEntry: NSTextField?
    var textPoint = NSPoint.zero
    var replacingText = false
    var numberEntry = false
    var priorText = ""
    var customPanel: NSColorPanel?
    var fontName: String?
    var scrollDistance: CGFloat = 0
    var sizeTip = ""
    var dismissal: DispatchWorkItem?
    let keyboardMap = ToolOptions.keys
    enum Mode {
        case idle, select, move
        case resize(Int)
        case mark
    }
    var mode = Mode.idle
    lazy var tools = ToolStrip { [weak self] in self?.performTool($0) }
    lazy var settings = InkInspector { [weak self] id, value in self?.adjust(id, value) }
    lazy var numbering = NumberPicker { [weak self] value in
        guard let self else { return }
        if jp_number(self.h) > 0 {
            jp_set_number(self.h, UInt32(value))
            self.invalidate()
        } else {
            jp_start_number(self.h, Int32(value))
        }
        self.updateUI()
    }
    lazy var prompt: NSView = {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 374, height: 78))
        let surface = InkSurface.make(in: host, frame: host.bounds, radius: 29)
        for (i, str) in [L("拖动选择截图区域"), L("单击截窗口    ·    ⌘ A 全屏    ·    Esc 退出")].enumerated() {
            let label = NSTextField(labelWithString: str)
            label.textColor = .white.withAlphaComponent(i == 0 ? 1 : 0.82)
            label.font = .systemFont(ofSize: i == 0 ? 17 : 13, weight: i == 0 ? .semibold : .regular)
            label.alignment = .center
            label.frame = CGRect(x: 0, y: i == 0 ? 14 : 43, width: host.frame.width, height: 24)
            surface.addSubview(label)
        }
        return host
    }()

    init(input: Frame, screen: NSRect, selected: NSRect?, values: [Int], color: UInt32) throws {
        document = try Document(input.image, scale: input.scale)
        area = NSRect(
            x: input.rect.minX - screen.minX, y: screen.maxY - input.rect.maxY, width: input.rect.width,
            height: input.rect.height)
        self.values = values
        self.color = color
        super.init(frame: NSRect(origin: .zero, size: screen.size))
        document.applyInk(values)
        image = input.image
        if let selection = selected {
            region = selection.offsetBy(dx: area.minX, dy: area.minY).intersection(area)
            if region.isNull { region = .zero }
        }
        addSubview(prompt)
        addSubview(tools)
        addSubview(numbering)
        addSubview(settings)
        settings.isHidden = true
        prompt.setFrameOrigin(.init(x: bounds.midX - prompt.frame.width / 2, y: bounds.midY - 39))
        updateUI()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if let hit, hit === prompt || hit.isDescendant(of: prompt) { return self }
        return hit
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
        if tool == 0 && !region.isEmpty && !sampleMode { addCursorRect(region, cursor: .openHand) }
        if tool == 11 && !region.isEmpty { addCursorRect(region, cursor: .iBeam) }
    }
    var documentRect: CGRect { region.offsetBy(dx: -area.minX, dy: -area.minY) }
    var handles: [NSPoint] {
        let r = region
        return [
            .init(x: r.minX, y: r.minY), .init(x: r.midX, y: r.minY), .init(x: r.maxX, y: r.minY),
            .init(x: r.maxX, y: r.midY), .init(x: r.maxX, y: r.maxY), .init(x: r.midX, y: r.maxY),
            .init(x: r.minX, y: r.maxY), .init(x: r.minX, y: r.midY),
        ]
    }
    func invalidate() {
        changed = true
        needsDisplay = true
    }
    func updateUI() {
        let active = !region.isEmpty && !hiddenControls && !sampleMode
        prompt.isHidden = !showHint || !region.isEmpty || sampleMode
        tools.isHidden = !active
        tools.fit(maxWidth: bounds.width - 24)
        tools.update(tool: tool, color: currentColor, canUndo: jp_can_undo(h), canRedo: jp_can_redo(h))
        let w = tools.frame.width
        let ht = tools.frame.height
        let x = (region.midX - w / 2).clamped(12, bounds.width - w - 12)
        var y = region.maxY + 12
        if y + ht > bounds.height - 10 { y = region.minY - ht - 12 }
        if y < 10 { y = bounds.height - ht - 16 }
        tools.setFrameOrigin(.init(x: round(x), y: round(y)))
        settings.update(
            size: currentSize, lines: values[1], numbers: values[2], marker: values[3], smoothing: values[4])
        let sw = settings.frame.width
        let sh = settings.frame.height
        let sx = region.minX > sw + 28 ? region.minX - sw - 14 : (region.maxX + 14).clamped(14, bounds.width - sw - 14)
        let sy = (region.isEmpty ? bounds.midY - sh / 2 : region.minY).clamped(16, bounds.height - sh - 16)
        var pos = CGRect(x: sx, y: sy, width: sw, height: sh)
        if pos.intersects(tools.frame) {
            pos.origin.y = y > sh + 24 ? y - sh - 10 : y + ht + 10
        }
        settings.setFrameOrigin(pos.origin)
        let selected = Int(jp_number(h))
        numbering.isHidden = !active || (tool != 7 && selected == 0)
        if !numbering.isHidden {
            numbering.update(number: selected > 0 ? selected : Int(jp_next_number(h)), selected: selected > 0)
            let bar = tools.frame
            let size = numbering.frame.size
            let centerX = (bar.midX - size.width / 2).rounded()
            let centerY = (bar.midY - size.height / 2).rounded()
            let above = bar.minY - size.height - 8
            let below = bar.maxY + 8
            let candidates = [
                CGPoint(x: bar.maxX + 8, y: centerY),
                CGPoint(x: bar.minX - size.width - 8, y: centerY),
                CGPoint(x: centerX, y: bar.minY >= region.maxY ? below : above),
                CGPoint(x: centerX, y: bar.minY >= region.maxY ? above : below),
            ]
            let safe = candidates.filter { bounds.insetBy(dx: 6, dy: 6).contains(CGRect(origin: $0, size: size)) }
            let origin = safe.first { settings.isHidden || !pos.intersects(CGRect(origin: $0, size: size)) }
            numbering.setFrameOrigin(origin ?? safe.first ?? CGPoint(x: 8, y: 8))
        }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }
    var currentSize: Int { jp_index(h) < 0 ? values[0] : max(1, Int(jp_selected_size(h).rounded())) }
    var currentColor: UInt32 { jp_index(h) < 0 ? color : jp_selected_color(h) }
    func adjust(_ key: Int, _ value: Int) {
        if key == 0 && jp_index(h) >= 0 {
            jp_size(h, Float(value))
        } else {
            values[key] = value
            document.applyInk(values)
            modified?(values, color)
        }
        invalidate()
        updateUI()
    }
    func choose(_ rgb: UInt32) {
        dismissWheel()
        if jp_index(h) >= 0 {
            jp_color(h, rgb)
            invalidate()
        } else {
            color = rgb
            modified?(values, color)
        }
        textEntry?.textColor = NSColor(inkRGB: rgb)
        updateUI()
    }
    func showWheel(_ point: NSPoint) {
        dismissWheel()
        let view = InkWheel(
            color: currentColor, pick: { [weak self] in self?.choose($0) },
            custom: { [weak self] in self?.openColors() })
        view.setFrameOrigin(
            .init(x: (point.x - 120).clamped(8, bounds.width - 248), y: (point.y - 120).clamped(8, bounds.height - 248))
        )
        addSubview(view)
        wheel = view
    }
    func dismissWheel() {
        wheel?.removeFromSuperview()
        wheel = nil
    }
    func openColors() {
        dismissWheel()
        let panel = NSColorPanel.shared
        customPanel = panel
        panel.level = .init(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.showsAlpha = false
        panel.color = NSColor(inkRGB: currentColor)
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.orderFront(nil)
    }
    @objc func colorChanged(_ sender: NSColorPanel) {
        guard let c = sender.color.usingColorSpace(.sRGB) else { return }
        choose(
            UInt32(round(c.redComponent * 255)) << 16 | UInt32(round(c.greenComponent * 255)) << 8
                | UInt32(round(c.blueComponent * 255)))
    }
    func finish() {
        customPanel?.setTarget(nil)
        customPanel?.orderOut(nil)
        customPanel?.level = .floating
        dismissal?.cancel()
        action = nil
        modified = nil
    }
    func showTip(_ text: String) {
        sizeTip = text
        needsDisplay = true
        dismissal?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.sizeTip = ""
            self?.needsDisplay = true
        }
        dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95, execute: work)
    }
    func drawTag(_ text: String, at position: NSPoint, swatch: UInt32? = nil) {
        let title = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white,
            ])
        let w = title.size().width + 22 + (swatch == nil ? 0 : 21)
        let box = NSRect(
            x: position.x.clamped(6, bounds.width - w - 6), y: position.y.clamped(6, bounds.height - 33), width: w,
            height: 27)
        NSColor(white: 0.09, alpha: 0.86).setFill()
        NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10).fill()
        if let swatch {
            NSColor(inkRGB: swatch).setFill()
            NSBezierPath(ovalIn: .init(x: box.minX + 9, y: box.minY + 6, width: 15, height: 15)).fill()
        }
        title.draw(at: .init(x: box.minX + (swatch == nil ? 11 : 32), y: box.midY - title.size().height / 2))
    }
    override func draw(_ dirtyRect: NSRect) {
        if changed {
            image = document.render()
            changed = false
        }
        guard let context = NSGraphicsContext.current?.cgContext, let image else { return }
        NSColor(white: 0.13, alpha: 1).setFill()
        bounds.fill()
        context.saveGState()
        context.translateBy(x: area.minX, y: area.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: area.size))
        context.restoreGState()
        if sampleMode {
            drawLoupe(image, at: pointer)
            return
        }
        let dim = NSBezierPath(rect: bounds)
        if !region.isEmpty { dim.append(NSBezierPath(rect: region)) }
        dim.windingRule = .evenOdd
        NSColor(white: 0.055, alpha: region.isEmpty ? min(overlayShade, 0.29) : overlayShade).setFill()
        dim.fill()
        if !region.isEmpty && !hiddenControls {
            NSColor.white.withAlphaComponent(0.96).setStroke()
            let edge = NSBezierPath(rect: region.insetBy(dx: -0.5, dy: -0.5))
            edge.lineWidth = 1
            edge.stroke()
            for p in handles {
                let knob = NSBezierPath(ovalIn: NSRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
                NSColor.white.setFill()
                knob.fill()
                NSColor(white: 0.2, alpha: 0.50).setStroke()
                knob.stroke()
            }
            if let s = document.selectedRect {
                let selected = NSBezierPath(rect: s.offsetBy(dx: area.minX, dy: area.minY).insetBy(dx: -4, dy: -4))
                selected.setLineDash([5, 3], count: 2, phase: 0)
                NSColor.systemBlue.setStroke()
                selected.stroke()
            }
            let dimensions =
                "\(Int((region.width*document.scale).rounded())) × \(Int((region.height*document.scale).rounded()))"
            if region.minY > 35
                && !tools.frame.intersects(CGRect(x: region.minX, y: region.minY - 34, width: 118, height: 30))
            {
                drawTag(dimensions, at: .init(x: region.minX, y: region.minY - 34))
            } else {
                drawTag(dimensions, at: .init(x: region.minX + 8, y: region.minY + 8))
            }
        }
        if promptsMagnifier && region.isEmpty && pointer != .zero { drawLoupe(image, at: pointer) }
        if !sizeTip.isEmpty {
            drawTag(sizeTip, at: .init(x: bounds.midX - 55, y: bounds.midY - 12), swatch: currentColor)
        }
    }
    func drawLoupe(_ image: CGImage, at p: NSPoint) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let rgb = sampledColor(at: p)
        let x = ((p.x - area.minX) * document.scale).rounded(.down).clamped(0, CGFloat(image.width - 1))
        let y = ((p.y - area.minY) * document.scale).rounded(.down).clamped(0, CGFloat(image.height - 1))
        let left = p.x + 180 > bounds.width ? p.x - 170 : p.x + 20
        let top = p.y + 185 > bounds.height ? p.y - 175 : p.y + 20
        let box = CGRect(x: left, y: top, width: 136, height: 136)
        let mask = NSBezierPath(roundedRect: box, xRadius: 20, yRadius: 20)
        cg.saveGState()
        mask.addClip()
        NSColor(white: 0.1, alpha: 0.9).setFill()
        box.fill()
        cg.interpolationQuality = .none
        let zoom: CGFloat = 8
        cg.translateBy(x: box.midX - (x + 0.5) * zoom, y: box.midY + (CGFloat(image.height) - y - 0.5) * zoom)
        cg.scaleBy(x: zoom, y: -zoom)
        cg.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        cg.restoreGState()
        let center = CGRect(x: box.midX - 4, y: box.midY - 4, width: 8, height: 8)
        NSColor.black.setStroke()
        NSBezierPath(rect: center.insetBy(dx: -1, dy: -1)).stroke()
        NSColor.white.setStroke()
        NSBezierPath(rect: center).stroke()
        mask.stroke()
        let text = sampleMode ? String(format: "#%06X", rgb) : "\(Int(x)) , \(Int(y))"
        drawTag(text, at: .init(x: left + 8, y: box.maxY + 4), swatch: rgb)
    }
    func sampledColor(at p: NSPoint) -> UInt32 {
        guard let img = image, let c = Pixels.context(1, 1) else { return 0 }
        let x = floor((p.x - area.minX) * document.scale).clamped(0, CGFloat(img.width - 1))
        let y = floor((p.y - area.minY) * document.scale).clamped(0, CGFloat(img.height - 1))
        c.draw(
            img,
            in: CGRect(x: -x, y: 1 - CGFloat(img.height) + y, width: CGFloat(img.width), height: CGFloat(img.height)))
        let rgb = c.data!.assumingMemoryBound(to: UInt8.self)
        return UInt32(rgb[0]) << 16 | UInt32(rgb[1]) << 8 | UInt32(rgb[2])
    }

    func point(_ event: NSEvent) -> NSPoint {
        let v = convert(event.locationInWindow, from: nil)
        let s = document.scale
        return NSPoint(
            x: area.minX + (round((v.x - area.minX) * s) / s).clamped(0, area.width),
            y: area.minY + (round((v.y - area.minY) * s) / s).clamped(0, area.height))
    }
    func confined(_ r: NSRect) -> NSRect {
        let w = min(r.width, area.width)
        let ht = min(r.height, area.height)
        return NSRect(
            x: r.minX.clamped(area.minX, area.maxX - w), y: r.minY.clamped(area.minY, area.maxY - ht), width: w,
            height: ht)
    }
    override func mouseMoved(with event: NSEvent) {
        pointer = point(event)
        if sampleMode || (region.isEmpty && promptsMagnifier) { needsDisplay = true }
    }
    override func mouseDown(with event: NSEvent) {
        start(point(event), flags: event.modifierFlags, clicks: event.clickCount)
    }
    func start(_ p: NSPoint, flags: NSEvent.ModifierFlags = [], clicks: Int = 1) {
        commitText()
        numbering.finishEditing()
        window?.makeFirstResponder(self)
        if wheel != nil {
            dismissWheel()
            return
        }
        if sampleMode {
            sampleMode = false
            let rgb = sampledColor(at: p)
            choose(rgb)
            showTip(String(format: "#%06X", rgb))
            return
        }
        anchor = p
        original = region
        if !region.isEmpty, let idx = handles.firstIndex(where: { hypot(p.x - $0.x, p.y - $0.y) < 7 }) {
            mode = .resize(idx)
        } else if region.isEmpty || !region.contains(p) || flags.contains(.option) {
            mode = .select
            jp_deselect(h)
            region = .zero
        } else if tool == 11 {
            beginText(p)
            return
        } else {
            if tool == 7 {
                let index = jp_number_at(h, Float(p.x - area.minX), Float(p.y - area.minY))
                if index >= 0 {
                    jp_select(h, index)
                    updateUI()
                    numbering.edit()
                    return
                }
            }
            jp_begin(h, Int32(tool), Float(p.x - area.minX), Float(p.y - area.minY), color, Float(values[0]))
            if tool == 0 && clicks > 1 && (jp_number(h) != 0 || jp_label_text(h) != nil) {
                jp_end(h)
                editSelected()
                return
            }
            if tool == 0 && jp_index(h) < 0 {
                jp_end(h)
                if clicks > 1 {
                    performTool(19)
                    return
                }
                mode = .move
            } else {
                mode = .mark
                invalidate()
            }
        }
        tools.isHidden = true
        numbering.isHidden = true
        prompt.isHidden = true
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) { drag(point(event), flags: event.modifierFlags) }
    func drag(_ p: NSPoint, flags: NSEvent.ModifierFlags = []) {
        var x = p.x
        var y = p.y
        let dx = x - anchor.x
        let dy = y - anchor.y
        func segment(_ a: NSPoint, _ b: NSPoint) -> NSRect {
            NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).intersection(area)
        }
        switch mode {
        case .idle: return
        case .mark:
            if flags.contains(.shift) {
                if tool == 2 || tool == 3 || tool == 6 {
                    let theta = round(atan2(dy, dx) * 4 / .pi) * .pi / 4
                    let d = hypot(dx, dy)
                    x = anchor.x + cos(theta) * d
                    y = anchor.y + sin(theta) * d
                } else if [4, 5, 8, 9, 10].contains(tool) {
                    let span = max(abs(dx), abs(dy))
                    x = anchor.x + (dx >= 0 ? span : -span)
                    y = anchor.y + (dy >= 0 ? span : -span)
                }
            }
            jp_drag(h, Float(x - area.minX), Float(y - area.minY))
            invalidate()
        case .select:
            if flags.contains(.shift) {
                let side = min(abs(dx), abs(dy))
                x = anchor.x + (dx >= 0 ? side : -side)
                y = anchor.y + (dy >= 0 ? side : -side)
            }
            region = segment(anchor, NSPoint(x: x, y: y))
        case .move: region = confined(original.offsetBy(dx: dx, dy: dy))
        case .resize(let index):
            let left = [0, 6, 7].contains(index)
            let top = [0, 1, 2].contains(index)
            let right = [2, 3, 4].contains(index)
            let bottom = [4, 5, 6].contains(index)
            var a = original.origin
            var b = NSPoint(x: original.maxX, y: original.maxY)
            if left { a.x += dx }
            if right { b.x += dx }
            if top { a.y += dy }
            if bottom { b.y += dy }
            if flags.contains(.shift) {
                if left { b.x -= dx }
                if right { a.x -= dx }
                if top { b.y -= dy }
                if bottom { a.y -= dy }
            }
            var result = segment(a, b)
            if flags.contains(.control) && !result.isEmpty {
                let ratio = original.width / original.height
                if result.width / result.height > ratio {
                    result.size.width = result.height * ratio
                    if left { result.origin.x = b.x - result.width }
                } else {
                    result.size.height = result.width / ratio
                    if top { result.origin.y = b.y - result.height }
                }
            }
            if result.width > 1 && result.height > 1 { region = result }
        }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) { stop(point(event), flags: event.modifierFlags) }
    func stop(_ p: NSPoint, flags: NSEvent.ModifierFlags = []) {
        if case .idle = mode { return }
        drag(p, flags: flags)
        switch mode {
        case .mark:
            jp_end(h)
            invalidate()
        case .select:
            if region.width < 1 || region.height < 1 {
                region =
                    windows.first(where: { $0.contains(anchor) })?.intersection(area)
                    ?? (original.isEmpty ? area : original)
            }
        default: break
        }
        mode = .idle
        updateUI()
        action?(30, self)
    }
    override func rightMouseDown(with event: NSEvent) {
        if wheel != nil { dismissWheel() } else { showWheel(point(event)) }
    }
    override func scrollWheel(with event: NSEvent) {
        guard !region.isEmpty else { return }
        scrollDistance += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.04 : 1)
        let steps = Int(scrollDistance)
        guard steps != 0 else { return }
        scrollDistance -= CGFloat(steps)
        adjust(0, min(32, max(1, currentSize + steps)))
        showTip(L("粗细    %@", String(currentSize)))
    }
    func editSelected() {
        guard let r = document.selectedRect else { return }
        let number = jp_number(h)
        let label = jp_label_text(h).map { String(cString: $0) }
        guard number > 0 || label != nil else { return }
        let whereToEdit = NSPoint(x: area.minX + r.minX, y: area.minY + r.minY)
        beginText(whereToEdit, initial: label ?? String(number), isNumber: number > 0)
    }
    func beginText(_ p: NSPoint, initial: String = "", isNumber: Bool = false) {
        replacingText = !initial.isEmpty
        numberEntry = isNumber
        priorText = initial
        let size = CGFloat(14 + currentSize * 2)
        let field = NSTextField(
            frame: NSRect(x: p.x, y: p.y, width: max(72, min(region.maxX - p.x, 530)), height: size * 1.55 + 6))
        field.placeholderString = L("输入文字")
        if isNumber { field.frame.size.width = 85 }
        field.stringValue = initial
        field.font = fontName.flatMap { NSFont(name: $0, size: size) } ?? .systemFont(ofSize: size, weight: .medium)
        field.textColor = NSColor(inkRGB: currentColor)
        field.focusRingType = .none
        field.delegate = self
        field.target = self
        field.action = #selector(submitText)
        textPoint = p
        textEntry = field
        addSubview(field)
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }
    @objc func submitText() { commitText() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            commitText(cancel: true)
            return true
        }
        return false
    }
    func controlTextDidEndEditing(_ obj: Notification) { commitText() }
    func commitText(cancel: Bool = false) {
        guard let field = textEntry else { return }
        textEntry = nil
        field.delegate = nil
        let str = field.stringValue
        if !cancel && !str.isEmpty && str != priorText, let font = field.font {
            if numberEntry {
                if let number = UInt32(str), (1...999).contains(number) {
                    jp_set_number(h, number)
                } else {
                    showTip(L("编号范围为 1 至 999"))
                }
            } else {
                document.text(
                    str, at: .init(x: textPoint.x - area.minX, y: textPoint.y - area.minY), color: currentColor,
                    size: currentSize, font: font, replacing: replacingText)
            }
            invalidate()
        }
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        updateUI()
    }
    func escape() {
        if wheel != nil {
            dismissWheel()
            return
        }
        if textEntry != nil {
            commitText(cancel: true)
            return
        }
        if sampleMode {
            sampleMode = false
            updateUI()
            return
        }
        if case .idle = mode {
            action?(20, self)
            return
        }
        jp_cancel(h)
        region = original
        mode = .idle
        invalidate()
        updateUI()
    }
    override func cancelOperation(_ sender: Any?) { escape() }
    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let command = !flags.intersection([.command, .control]).isEmpty
        if event.keyCode == 53 {
            escape()
            return
        }
        if [123, 124, 125, 126].contains(event.keyCode) && !region.isEmpty {
            let step = (flags.contains(.option) ? 10 : 1) / document.scale
            let dx: CGFloat = event.keyCode == 123 ? -step : (event.keyCode == 124 ? step : 0)
            let dy: CGFloat = event.keyCode == 126 ? -step : (event.keyCode == 125 ? step : 0)
            if jp_index(h) >= 0 {
                jp_move(h, Float(dx), Float(dy))
                invalidate()
            } else if flags.contains(.shift) {
                region.size = NSSize(
                    width: max(step, min(area.maxX - region.minX, region.width + dx)),
                    height: max(step, min(area.maxY - region.minY, region.height + dy)))
            } else {
                region = confined(region.offsetBy(dx: dx, dy: dy))
            }
            updateUI()
            return
        }
        if command {
            switch key {
            case "z": performTool(flags.contains(.shift) ? 16 : 15)
            case "y": performTool(16)
            case "c": performTool(19)
            case "s": performTool(flags.contains(.shift) ? 28 : 18)
            case "p": performTool(17)
            case "o": performTool(22)
            case "a": performTool(23)
            case "m": performTool(0)
            case "q", "w": performTool(20)
            default: super.keyDown(with: event)
            }
            return
        }
        switch event.keyCode {
        case 36, 76: performTool(19)
        case 49: performTool(14)
        case 51, 117: performTool(24)
        case 48:
            hiddenControls.toggle()
            settings.isHidden = true
            dismissWheel()
            updateUI()
        default:
            if !numbering.isHidden && key.count == 1 && "0123456789".contains(key) {
                numbering.edit(startingWith: key)
            } else if key == "g" {
                performTool(26)
            } else if let char = key.first, let idx = keyboardMap.firstIndex(of: char) {
                performTool(idx)
            } else if key == "+" || key == "=" {
                adjust(0, min(32, currentSize + 1))
            } else if key == "-" {
                adjust(0, max(1, currentSize - 1))
            }
        }
    }

    func performTool(_ id: Int) {
        commitText()
        numbering.finishEditing()
        dismissWheel()
        switch id {
        case 0...12:
            jp_deselect(h)
            if region.isEmpty { region = area }
            tool = id
            sampleMode = false
        case 13: showWheel(.init(x: tools.frame.midX, y: tools.frame.minY - 126))
        case 14: settings.isHidden.toggle()
        case 15:
            _ = jp_undo(h)
            invalidate()
        case 16:
            _ = jp_redo(h)
            invalidate()
        case 21:
            more()
            return
        case 23: region = area
        case 24:
            jp_delete(h)
            invalidate()
        case 25:
            jp_clear(h)
            invalidate()
        case 26:
            sampleMode = true
            pointer = convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
            settings.isHidden = true
        case 27: if let previous = rememberLast { region = confined(previous) }
        case 36:
            editSelected()
            return
        case 31:
            jp_reorder(h, jp_count(h) - 1)
            invalidate()
        case 32:
            jp_reorder(h, 0)
            invalidate()
        case 33:
            hiddenControls.toggle()
            settings.isHidden = true
        default:
            if id != 20 && region.isEmpty { region = area }
            action?(id, self)
            return
        }
        updateUI()
        window?.makeFirstResponder(self)
    }
    @objc func menuTool(_ item: NSMenuItem) { performTool(item.tag) }
    @objc func pickLayer(_ item: NSMenuItem) {
        tool = 0
        jp_select(h, Int32(item.tag))
        updateUI()
    }
    func more() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func item(_ title: String, _ tag: Int, _ valid: Bool = true) {
            let i = menu.addItem(withTitle: title, action: #selector(menuTool(_:)), keyEquivalent: "")
            i.target = self
            i.tag = tag
            i.isEnabled = valid
        }
        let count = jp_count(h)
        let layerMenu = NSMenu(title: L("图层"))
        let parent = menu.addItem(withTitle: L("标注图层  ·  %@", String(count)), action: nil, keyEquivalent: "")
        let labels = ToolOptions.names
        for index in (0..<Int(count)).reversed() {
            let name = labels[Int(jp_kind(h, Int32(index)))]
            let layer = layerMenu.addItem(
                withTitle: "\(index+1)    \(name)", action: #selector(pickLayer(_:)), keyEquivalent: "")
            layer.target = self
            layer.tag = index
            layer.state = jp_index(h) == index ? .on : .off
        }
        parent.submenu = layerMenu
        parent.isEnabled = count > 0
        item(L("编辑文字或编号    双击"), 36, jp_number(h) != 0 || jp_label_text(h) != nil)
        item(L("置于最上层"), 31, jp_index(h) >= 0)
        item(L("置于最下层"), 32, jp_index(h) >= 0)
        item(L("删除所选标注    ⌫"), 24, jp_index(h) >= 0)
        item(L("清除所有标注"), 25, count > 0)
        menu.addItem(.separator())
        item(L("从画面取色    G"), 26)
        item(L("全选画面    ⌘A"), 23)
        item(L("恢复上次选区"), 27, rememberLast != nil)
        item(L("隐藏工具栏    Tab"), 33)
        menu.addItem(.separator())
        item(L("快速保存    ⇧⌘S"), 28)
        item(L("使用其他应用打开…    ⌘O"), 22)
        item(L("系统分享…"), 29)
        item(L("复制识别的文字"), 34)
        item(L("上传到 Imgur…"), 35)
        menu.popUp(positioning: nil, at: NSPoint(x: tools.frame.maxX - 86, y: tools.frame.maxY), in: self)
    }
}
