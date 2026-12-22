import AppKit
import ScreenCaptureKit

extension AppController {
    func captureStart(_ id: Int, delay: Double) {
        guard !busy, capture == nil else { return }
        busy = true
        console?.orderOut(nil)
        if !isCLI && delay > 0 { status?.button?.title = " \(Int(delay))s" }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + (isCLI ? 0 : 0.22)) { [weak self] in
            guard let self else { return }
            self.status?.button?.title = ""
            Task { @MainActor in
                defer { self.busy = false }
                do {
                    let index = id >= 100 ? id - 100 : self.cli?.screen
                    let target: NSScreen
                    if let index {
                        guard NSScreen.screens.indices.contains(index) else { throw Failure(L("显示器编号不存在")) }
                        target = NSScreen.screens[index]
                    } else {
                        guard let active = Frame.screenUnderMouse() else { throw Failure(L("未连接显示器")) }
                        target = active
                    }
                    let combine = id == 43 || (self.isCLI && self.cli?.command == "full" && index == nil)
                    let f = try await Frame.grab(
                        screen: combine ? nil : target, cursor: self.defaults.bool(forKey: "cursor"))
                    let whole = NSRect(origin: .zero, size: f.rect.size)
                    let requested = self.cli?.region ?? (id == 42 ? self.lastRegion : nil)
                    let r = (requested ?? whole).intersection(whole)
                    guard !r.isEmpty else { throw Failure(L("选区在当前屏幕范围外")) }
                    if self.isCLI && (id == 2 || (requested != nil && self.cli?.accept == true)) {
                        guard let result = f.image.cropping(to: r.applying(.init(scaleX: f.scale, y: f.scale)).integral)
                        else {
                            throw Failure(L("无法裁剪指定区域"))
                        }
                        try self.deliverCLI(
                            result, rect: r, scale: f.scale,
                            point: .init(x: f.rect.minX + r.minX, y: f.rect.maxY - r.minY))
                    } else if id == 43 {
                        Pixels.copy(f.image)
                        self.record(f.image, scale: f.scale)
                    } else {
                        let selected = requested != nil ? r : (id == 2 || id >= 100 ? whole : nil)
                        try self.presentFrame(f, on: target, selected: selected, imported: false)
                    }
                } catch {
                    if self.isCLI {
                        diagnostic(error.localizedDescription)
                        exit(1)
                    }
                    self.alert(L("无法截取屏幕"), error.localizedDescription + "\n" + L("可先在控制台打开本地图片进行标注。"))
                }
            }
        }
    }
    func importImage(_ image: CGImage, _ scale: CGFloat) {
        guard capture == nil, !busy, let screen = Frame.screenUnderMouse() else { return }
        console?.orderOut(nil)
        let f = Frame.imported(image, max(1, scale), screen: screen)
        do { try presentFrame(f, on: screen, selected: NSRect(origin: .zero, size: f.rect.size), imported: true) } catch
        { alert(L("无法显示图片"), error.localizedDescription) }
    }
    func presentFrame(_ f: Frame, on screen: NSScreen, selected: NSRect?, imported: Bool) throws {
        let view = try Canvas(input: f, screen: screen.frame, selected: selected, values: ink, color: currentRGB)
        fromPicture = imported
        view.overlayShade = CGFloat(defaults.integer(forKey: "shade")) / 100
        view.promptsMagnifier = defaults.bool(forKey: "magnify")
        view.showHint = defaults.bool(forKey: "hint")
        view.rememberLast = imported ? nil : lastRegion
        view.fontName = defaults.string(forKey: "fontName")
        if !imported,
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
            let main = NSScreen.screens.first
        {
            view.windows = list.compactMap { info in
                guard info[kCGWindowLayer as String] as? Int == 0,
                    let values = info[kCGWindowBounds as String] as? NSDictionary,
                    let global = CGRect(dictionaryRepresentation: values), global.width > 36, global.height > 36
                else { return nil }
                return global.offsetBy(dx: -screen.frame.minX, dy: main.frame.maxY - screen.frame.maxY)
            }
        }
        view.action = { [weak self] operation, canvas in self?.operate(operation, canvas) }
        view.modified = { [weak self] fields, color in
            self?.ink = fields
            self?.currentRGB = color
        }
        view.updateUI()
        let panel = CapturePanel(screen: screen, canvas: view)
        capture = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)
    }
    func closeCapture() {
        guard let panel = capture else { return }
        (panel.contentView as? Canvas)?.finish()
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
        capture = nil
        syncConsole()
    }
    func deliverCLI(_ image: CGImage, rect: CGRect, scale: CGFloat, point: CGPoint) throws {
        guard let cli else { return }
        let acted = try cli.deliver(image, rect: rect)
        if !acted { Pixels.copy(image) }
        if cli.command == "gui" && cli.region == nil { defaults.set(NSStringFromRect(rect), forKey: "lastRegion") }
        if cli.pin {
            library.pin(image, scale: scale, at: point)
            library.onLastPinClosed = { exit(0) }
        } else {
            exit(0)
        }
    }
    func record(_ image: CGImage, scale: CGFloat, file: URL? = nil) {
        library.record(image, scale: scale, file: file, limit: defaults.integer(forKey: "limit"))
    }
    func operate(_ id: Int, _ view: Canvas) {
        if id == 20 {
            closeCapture()
            if isCLI { exit(1) }
            return
        }
        if id == 30 {
            if isCLI && cli?.accept == true { operate(19, view) }
            return
        }
        guard let panel = capture, let image = view.document.crop(view.documentRect) else {
            NSSound.beep()
            return
        }
        let scale = view.document.scale
        let loc = NSPoint(x: panel.frame.minX + view.region.minX, y: panel.frame.maxY - view.region.minY)
        let rect = view.documentRect
        if !fromPicture { defaults.set(NSStringFromRect(rect), forKey: "lastRegion") }
        if isCLI && (id == 19 || cli?.hasActions == true) {
            closeCapture()
            do { try deliverCLI(image, rect: rect, scale: scale, point: loc) } catch {
                diagnostic(error.localizedDescription)
                exit(1)
            }
            return
        }
        func restore() {
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(view)
        }
        panel.orderOut(nil)
        do {
            var saved: URL?
            switch id {
            case 17: library.pin(image, scale: scale, at: loc)
            case 18, 28:
                guard let url = try save(image, quick: id == 28) else {
                    restore()
                    return
                }
                saved = url
                if defaults.bool(forKey: "copySaved") { Pixels.copy(image) }
            case 19: Pixels.copy(image)
            case 22:
                guard let url = try openUsing(image) else {
                    restore()
                    return
                }
                saved = url
            case 29:
                share(image)
            case 34:
                recognize(image)
            case 35:
                if !upload(image) {
                    restore()
                    return
                }
            default:
                restore()
                return
            }
            record(image, scale: scale, file: saved)
            closeCapture()
            if isCLI && id != 17 { exit(0) }
        } catch {
            alert(L("无法完成操作"), error.localizedDescription)
            restore()
        }
    }
}
