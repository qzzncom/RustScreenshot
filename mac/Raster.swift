import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Pixels {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let layout = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    static func context(_ width: Int, _ height: Int) -> CGContext? {
        guard width > 0, height > 0, width <= 40_000, height <= 40_000, width * height <= 70_000_000 else { return nil }
        return CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 4 * width, space: space, bitmapInfo: layout)
    }
    static func rgba(_ image: CGImage) -> CGContext? {
        guard let cg = context(image.width, image.height) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        cg.setFillColor(gray: 1, alpha: 1)
        cg.fill(rect)
        cg.draw(image, in: rect)
        return cg
    }
    static func export(_ image: CGImage, to url: URL, type: UTType = .png) throws {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw Failure(L("无法使用此图片格式"))
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw Failure(L("无法生成图片")) }
        try (data as Data).write(to: url, options: .atomic)
    }
    static func copy(_ image: CGImage) {
        let paste = NSPasteboard.general
        let item = NSPasteboardItem()
        let png = NSMutableData()
        if let dest = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, image, nil)
            if CGImageDestinationFinalize(dest) { item.setData(png as Data, forType: .png) }
        }
        if let tiff = NSBitmapImageRep(cgImage: image).tiffRepresentation { item.setData(tiff, forType: .tiff) }
        paste.clearContents()
        paste.writeObjects([item])
    }
}

final class Document {
    let handle: UnsafeMutableRawPointer
    let width: Int, height: Int, scale: CGFloat
    var size: NSSize { NSSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale) }
    init(_ image: CGImage, scale: CGFloat) throws {
        width = image.width
        height = image.height
        self.scale = scale
        guard scale > 0, let cg = Pixels.rgba(image), let data = cg.data,
            let handle = jp_new(data.assumingMemoryBound(to: UInt8.self), UInt32(width), UInt32(height), Float(scale))
        else {
            throw Failure(L("图片过大或无法载入，请选择 7000 万像素以内的图片。"))
        }
        self.handle = handle
    }
    deinit { jp_free(handle) }
    func render() -> CGImage? {
        // A snapshot must not outlive the borrowed Rust buffer, even when Core Animation defers drawing.
        guard let bytes = jp_render(handle),
            let provider = CGDataProvider(data: Data(bytes: bytes, count: width * height * 4) as CFData)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: Pixels.space,
            bitmapInfo: CGBitmapInfo(rawValue: Pixels.layout), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
    func crop(_ rect: CGRect) -> CGImage? {
        let pixels = rect.applying(.init(scaleX: scale, y: scale)).integral
        return render()?.cropping(to: pixels)
    }
    func applyInk(_ values: [Int]) {
        jp_smoothing(handle, Int32(values[4]))
        jp_opacity(handle, 1 - Float(values[1]) / 100, 1 - Float(values[2]) / 100, 1 - Float(values[3]) / 100)
    }
    var selectedRect: NSRect? {
        var box = [Float](repeating: 0, count: 4)
        guard jp_selection(handle, &box) > 0 else { return nil }
        return CGRect(x: CGFloat(box[0]), y: CGFloat(box[1]), width: CGFloat(box[2]), height: CGFloat(box[3]))
    }
    func text(_ string: String, at point: NSPoint, color: UInt32, size: Int, font: NSFont, replacing: Bool = false) {
        let body = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor.white])
        let area = body.size()
        let w = Int(ceil((area.width + 6) * scale))
        let h = Int(ceil((area.height + 4) * scale))
        guard let context = Pixels.context(w, h), let data = context.data else { return }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        body.draw(at: CGPoint(x: 3, y: 2))
        NSGraphicsContext.restoreGraphicsState()
        _ = jp_label(
            handle, Float(point.x), Float(point.y), data.assumingMemoryBound(to: UInt8.self), UInt32(w), UInt32(h),
            color, Float(size), string, replacing)
    }
}

struct Frame {
    let image: CGImage
    let rect: NSRect  // in AppKit global coordinates, origin at the lower left
    var scale: CGFloat { CGFloat(image.width) / rect.width }
    static func imported(_ image: CGImage, _ preferred: CGFloat, screen: NSScreen) -> Frame {
        let area = screen.frame.insetBy(dx: 26, dy: 70)
        let s = max(preferred, CGFloat(image.width) / area.width, CGFloat(image.height) / area.height)
        let w = CGFloat(image.width) / s
        let h = CGFloat(image.height) / s
        return Frame(
            image: image, rect: NSRect(x: screen.frame.midX - w / 2, y: screen.frame.midY - h / 2, width: w, height: h))
    }
    static func screenUnderMouse() -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }
    @MainActor static func grab(screen: NSScreen?, cursor: Bool) async throws -> Frame {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screens = screen.map { [$0] } ?? NSScreen.screens
        var frames = [Frame]()
        for target in screens {
            guard let id = target.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
                let d = content.displays.first(where: { $0.displayID == id })
            else { throw Failure(L("显示器已更改，请重新截图。")) }
            let filter = SCContentFilter(display: d, excludingWindows: [])
            let cfg = SCStreamConfiguration()
            cfg.width = Int((target.frame.width * target.backingScaleFactor).rounded())
            cfg.height = Int((target.frame.height * target.backingScaleFactor).rounded())
            cfg.showsCursor = cursor
            cfg.capturesAudio = false
            cfg.colorSpaceName = CGColorSpace.sRGB
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            frames.append(Frame(image: image, rect: target.frame))
        }
        guard let first = frames.first else { throw Failure(L("找不到可用显示器")) }
        if frames.count == 1 { return first }
        let area = frames.reduce(CGRect.null) { $0.union($1.rect) }
        let scale = frames.map(\.scale).max() ?? 1
        guard let ctx = Pixels.context(Int(area.width * scale), Int(area.height * scale)) else {
            throw Failure(L("所有屏幕合并后过大，请改用单屏截图。"))
        }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -area.minX, y: -area.minY)
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(area)
        for frame in frames { ctx.draw(frame.image, in: frame.rect) }
        guard let composite = ctx.makeImage() else { throw Failure(L("合并多屏截图失败")) }
        return Frame(image: composite, rect: area)
    }
}
