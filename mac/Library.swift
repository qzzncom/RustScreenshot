import AppKit
import ImageIO
import UniformTypeIdentifiers

// The main-thread owner of both windows. History is opt-in. A pinned image
// owns its pixels independently of the history retention policy.
final class ClipLibrary: NSObject {
    var onOpen: ((CGImage, CGFloat) -> Void)?
    private let archive = ClipArchive()
    private var pins: [ClipPin] = []
    var onLastPinClosed: (() -> Void)?
    private var history: ClipBrowser?

    func pin(_ image: CGImage, scale: CGFloat, at topLeft: NSPoint) {
        let pin = ClipPin(image, scale: scale, topLeft: topLeft)
        pin.onEdit = { [weak self] image, scale in self?.onOpen?(image, scale) }
        pin.onClose = { [weak self] window in
            self?.pins.removeAll { $0 === window }
            if self?.pins.isEmpty == true { self?.onLastPinClosed?() }
        }
        pins.append(pin)
        pin.orderFrontRegardless()
    }

    func reloadLanguage() {
        for pin in pins { pin.reloadLanguage() }
        history?.reloadLanguage()
    }

    func closeAllPins() {
        for pin in pins { pin.close() }
    }

    func record(_ image: CGImage, scale: CGFloat, file: URL?, limit: Int) {
        guard limit > 0 else { return }
        refresh(.append(image, ClipImage.scale(scale), file?.lastPathComponent, limit))
    }

    func showHistory() {
        if history == nil {
            let browser = ClipBrowser(archive)
            browser.edit = { [weak self] image, scale in self?.onOpen?(image, scale) }
            browser.pin = { [weak self] image, scale, point in self?.pin(image, scale: scale, at: point) }
            browser.clear = { [weak self] in self?.clearHistory() }
            browser.remove = { [weak self] id in self?.refresh(.remove(id)) }
            history = browser
        }
        NSApp.activate(ignoringOtherApps: true)
        history?.makeKeyAndOrderFront(nil)
        refresh(.list)
    }

    func clearHistory() {
        if ClipImage.confirm(L("要清空截图历史吗？"), button: L("清空历史")) {
            refresh(.clear)
        }
    }

    private func refresh(_ update: ClipArchive.Update) {
        archive.perform(update) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let entries):
                if let history, history.isVisible { history.populate(entries) }
            case .failure(let error):
                if history?.isVisible == true || !update.isAppend {
                    ClipImage.warn(error)
                } else {
                    // A background capture must not leave a modal over the next selection.
                    NSLog("%@", L("截屏pro 2.0 截图历史写入失败 %@", error.localizedDescription))
                }
            }
        }
    }
}

private enum ClipImage {
    static func scale(_ s: CGFloat) -> CGFloat { s.isFinite && s > 0 ? s : 1 }

    static func display(_ image: CGImage, _ s: CGFloat) -> NSImage {
        NSImage(
            cgImage: image,
            size: NSSize(width: CGFloat(image.width) / scale(s), height: CGFloat(image.height) / scale(s)))
    }

    static func png(_ image: CGImage) throws -> Data {
        let bytes = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
        return bytes as Data
    }

    static func copy(_ image: CGImage, _ scale: CGFloat) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if !pasteboard.writeObjects([display(image, scale)]) { NSSound.beep() }
    }

    static func save(_ image: CGImage) {
        let picker = NSSavePanel()
        picker.allowedContentTypes = [.png]
        picker.canCreateDirectories = true
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        picker.nameFieldStringValue = L("截屏pro %@.png", formatter.string(from: Date()))
        NSApp.activate(ignoringOtherApps: true)
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do { try png(image).write(to: url, options: .atomic) } catch { warn(error) }
    }

    static func warn(_ error: Error) {
        NSAlert(error: error).runModal()
    }

    static func confirm(_ question: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = L("仅删除截屏pro 2.0 的本机历史副本，已另存的文件和当前贴图都会保留。")
        alert.addButton(withTitle: L("取消"))
        alert.addButton(withTitle: button).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }
}

// Each entry is one ordinary PNG in a private folder. The dedicated extension
// and a typed UUID keep user-named image files out of automatic pruning.
// Metadata lives in the PNG, so an interrupted write never orphans an index.
private struct ClipRecord: Codable {
    let id: UUID
    let date: Date
    let scale: CGFloat
    let title: String?
    let width: Int
    let height: Int
    var filename: String { id.uuidString + ".jpclip" }
    var dimensions: String { "\(width) × \(height)" }
}

private final class ClipArchive {
    enum Update {
        case list
        case append(CGImage, CGFloat, String?, Int)
        case remove(UUID)
        case clear
        var isAppend: Bool {
            if case .append = self { return true }
            return false
        }
    }
    private let queue = DispatchQueue(label: "local.JiePingPro.Next.history", qos: .utility)
    private let fm = FileManager.default
    private let marker = "JP2-"

    private func directory() throws -> URL {
        var root = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        for part in ["local.JiePingPro.Next", "History"] {
            root.appendPathComponent(part, isDirectory: true)
            if !fm.fileExists(atPath: root.path) {
                try fm.createDirectory(
                    at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
            let info = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink != true else { throw CocoaError(.fileReadNoPermission) }
        }
        var privacy = URLResourceValues()
        privacy.isExcludedFromBackup = true
        try? root.setResourceValues(privacy)
        return root
    }

    private func source(_ file: URL) -> CGImageSource? {
        guard file.pathExtension == "jpclip",
            UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
            let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
            info.isRegularFile == true, info.isSymbolicLink != true
        else { return nil }
        return CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    func encode(_ entry: ClipRecord, _ image: CGImage) throws -> Data {
        let bytes = NSMutableData()
        let text = marker + (try JSONEncoder().encode(entry)).base64EncodedString()
        guard let dest = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        let props = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: text]]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        return bytes as Data
    }

    func decode(_ src: CGImageSource) -> ClipRecord? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
            let png = props[kCGImagePropertyPNGDictionary as String] as? [String: Any],
            let text = png[kCGImagePropertyPNGDescription as String] as? String, text.hasPrefix(marker),
            let data = Data(base64Encoded: String(text.dropFirst(marker.count)))
        else { return nil }
        return try? JSONDecoder().decode(ClipRecord.self, from: data)
    }

    private func update(_ change: Update) throws -> [ClipRecord] {
        let root = try directory()
        var records = try fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]
        )
        .compactMap { file -> ClipRecord? in
            guard let src = source(file), let record = decode(src),
                record.filename == file.lastPathComponent
            else { return nil }
            return record
        }.sorted { $0.date > $1.date }
        let discard: [ClipRecord]
        switch change {
        case .list: return records
        case .append(let image, let scale, let title, let limit):
            guard limit > 0 else { return records }
            let entry = ClipRecord(
                id: UUID(), date: Date(), scale: scale, title: title,
                width: image.width, height: image.height)
            let file = root.appendingPathComponent(entry.filename)
            try encode(entry, image).write(to: file, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            records.insert(entry, at: 0)
            discard = Array(records.dropFirst(limit))
        case .clear: discard = records
        case .remove(let id): discard = records.filter { $0.id == id }
        }
        for entry in discard {
            try fm.removeItem(at: root.appendingPathComponent(entry.filename))
        }
        let removed = Set(discard.map(\.id))
        return records.filter { !removed.contains($0.id) }
    }

    func perform(_ update: Update, completion: @escaping (Result<[ClipRecord], Error>) -> Void) {
        queue.async {
            let result = autoreleasepool { Result { try self.update(update) } }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func read(_ entry: ClipRecord, maxPixels: Int? = nil, then: @escaping (CGImage?) -> Void) {
        queue.async {
            let image: CGImage? = autoreleasepool {
                guard let root = try? self.directory(),
                    let src = self.source(root.appendingPathComponent(entry.filename)),
                    self.decode(src)?.id == entry.id
                else { return nil }
                if let maxPixels {
                    let options: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                        kCGImageSourceShouldCacheImmediately: true,
                    ]
                    return CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary)
                }
                return CGImageSourceCreateImageAtIndex(
                    src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            }
            DispatchQueue.main.async { then(image) }
        }
    }
}

// MARK: - Floating pin

private final class ClipPin: NSPanel, NSWindowDelegate {
    var onEdit: ((CGImage, CGFloat) -> Void)?
    var onClose: ((ClipPin) -> Void)?
    private let image: CGImage
    private let factor: CGFloat
    private let canvas: ClipPinView
    private var zoom: CGFloat = 1
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(_ image: CGImage, scale: CGFloat, topLeft: NSPoint) {
        self.image = image
        self.factor = ClipImage.scale(scale)
        self.canvas = ClipPinView(ClipImage.display(image, scale))
        super.init(
            contentRect: NSRect(origin: .zero, size: canvas.picture.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        reloadLanguage()
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = canvas
        delegate = self
        resize(1, anchor: topLeft, relative: NSPoint(x: 0, y: 1), hint: false)
    }

    func reloadLanguage() {
        title = L("截屏pro 贴图")
        canvas.reloadLanguage()
    }

    func windowWillClose(_ notification: Notification) { onClose?(self) }

    private func resize(_ value: CGFloat, anchor: NSPoint, relative: NSPoint, hint: Bool) {
        let natural = canvas.picture.size
        let area = (NSScreen.screens.first { $0.frame.contains(anchor) } ?? screen ?? NSScreen.main)?.visibleFrame
        let maximum = area.map { min(8, $0.width / natural.width, $0.height / natural.height) } ?? 8
        zoom = min(maximum, max(min(1, 64 / max(natural.width, natural.height)), value))
        let width = max(1, natural.width * zoom)
        let height = max(1, natural.height * zoom)
        var x = anchor.x - width * relative.x
        var y = anchor.y - height * relative.y
        if let area {
            x = max(area.minX, min(area.maxX - width, x))
            y = max(area.minY, min(area.maxY - height, y))
        }
        setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        if hint { canvas.flash("\(Int((zoom * 100).rounded()))%") }
    }

    func magnify(by multiplier: CGFloat, at point: NSPoint) {
        let relative = NSPoint(x: point.x / max(1, frame.width), y: point.y / max(1, frame.height))
        resize(zoom * multiplier, anchor: convertPoint(toScreen: point), relative: relative, hint: true)
    }

    func fade(to value: CGFloat) {
        alphaValue = min(1, max(0.15, value))
        canvas.flash(L("不透明度 %@", String(Int((alphaValue * 100).rounded())) + "%"))
    }

    @objc func resetPin() {
        alphaValue = 1
        resize(1, anchor: NSPoint(x: frame.midX, y: frame.midY), relative: NSPoint(x: 0.5, y: 0.5), hint: true)
    }

    @objc private func zoomIn() { magnify(by: 1.2, at: NSPoint(x: frame.width / 2, y: frame.height / 2)) }
    @objc private func zoomOut() { magnify(by: 1 / 1.2, at: NSPoint(x: frame.width / 2, y: frame.height / 2)) }
    @objc private func copyPin() {
        ClipImage.copy(image, factor)
        canvas.flash(L("已复制"))
    }
    @objc private func savePin() { ClipImage.save(image) }
    @objc private func editPin() { onEdit?(image, factor) }
    @objc private func closePin() { close() }
    @objc private func setOpacity(_ item: NSMenuItem) { fade(to: CGFloat(item.tag) / 100) }

    func actions() -> NSMenu {
        let menu = NSMenu()
        func item(_ title: String, _ icon: String, _ key: String, _ action: Selector) {
            let button = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            button.target = self
            button.image = NSImage(systemSymbolName: icon, accessibilityDescription: title)
        }
        item(L("复制"), "doc.on.doc", "c", #selector(copyPin))
        item(L("另存为…"), "square.and.arrow.down", "s", #selector(savePin))
        item(L("继续标注"), "pencil.tip", "e", #selector(editPin))
        menu.addItem(.separator())
        item(L("放大"), "plus.magnifyingglass", "=", #selector(zoomIn))
        item(L("缩小"), "minus.magnifyingglass", "-", #selector(zoomOut))
        let opacity = menu.addItem(withTitle: L("不透明度"), action: nil, keyEquivalent: "")
        opacity.image = NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: L("不透明度"))
        let levels = NSMenu()
        for percent in [100, 85, 70, 50, 30, 15] {
            let level = levels.addItem(withTitle: "\(percent)%", action: #selector(setOpacity(_:)), keyEquivalent: "")
            level.target = self
            level.tag = percent
            level.state = abs(alphaValue * 100 - CGFloat(percent)) < 0.5 ? .on : .off
        }
        opacity.submenu = levels
        item(L("复位大小与透明度"), "arrow.counterclockwise", "0", #selector(resetPin))
        menu.addItem(.separator())
        item(L("关闭贴图"), "xmark", "w", #selector(closePin))
        return menu
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c": copyPin()
            case "s": savePin()
            case "e": editPin()
            case "w": closePin()
            case "0": resetPin()
            case "=", "+": zoomIn()
            case "-": zoomOut()
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { close() }
}

private final class ClipPinView: NSView {
    let picture: NSImage
    private let closeButton = NSButton()
    private var hint: String?
    private var timer: Timer?
    private var pin: ClipPin? { window as? ClipPin }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { true }

    init(_ picture: NSImage) {
        self.picture = picture
        super.init(frame: NSRect(origin: .zero, size: picture.size))
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.masksToBounds = true
        layer?.borderWidth = 0.6
        layer?.borderColor = NSColor(white: 0.5, alpha: 0.35).cgColor
        closeButton.isBordered = false
        closeButton.imagePosition = .imageOnly
        closeButton.contentTintColor = .white
        closeButton.title = ""
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.wantsLayer = true
        closeButton.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.68).cgColor
        closeButton.layer?.cornerRadius = 10
        closeButton.isHidden = true
        addSubview(closeButton)
        addTrackingArea(
            NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    func reloadLanguage() {
        toolTip = L("拖动移位 · 滚轮缩放 · ⌥ 滚轮调整透明度 · 双击复位 · 右键更多")
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("关闭贴图"))
        closeButton.toolTip = L("关闭贴图") + "  Esc"
        timer?.invalidate()
        hint = nil
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        closeButton.frame = NSRect(x: 6, y: bounds.height - 26, width: 20, height: 20)
    }

    @objc private func closeClicked() { window?.close() }
    override func mouseEntered(with event: NSEvent) { closeButton.isHidden = min(bounds.width, bounds.height) < 30 }
    override func mouseExited(with event: NSEvent) { closeButton.isHidden = true }

    func flash(_ message: String) {
        hint = message
        needsDisplay = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: false) { [weak self] _ in
            self?.hint = nil
            self?.needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        picture.draw(in: bounds)
        guard let hint else { return }
        let text = NSAttributedString(
            string: hint,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white,
            ])
        let size = text.size()
        let rect = NSRect(x: (bounds.width - size.width) / 2, y: 12, width: size.width, height: size.height)
        NSColor(white: 0.10, alpha: 0.78).setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: -9, dy: -4), xRadius: 9, yRadius: 9).fill()
        text.draw(in: rect)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        window?.makeKey()
        window?.makeFirstResponder(self)
        if event.clickCount > 1 { pin?.resetPin() } else { window?.performDrag(with: event) }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let pin { NSMenu.popUpContextMenu(pin.actions(), with: event, for: self) }
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = min(4, max(-4, event.scrollingDeltaY / (event.hasPreciseScrollingDeltas ? 20 : 1)))
        guard delta != 0, let pin else { return }
        if event.modifierFlags.contains(.option) {
            pin.fade(to: pin.alphaValue + delta * 0.05)
        } else {
            pin.magnify(by: pow(1.10, delta), at: event.locationInWindow)
        }
    }
    override func magnify(with event: NSEvent) { pin?.magnify(by: 1 + event.magnification, at: event.locationInWindow) }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { window?.close() } else { super.keyDown(with: event) }
    }
}

// MARK: - Local screenshot history

private final class ClipRow: NSTableCellView {
    let thumbnail = NSImageView()
    let stamp = NSTextField(labelWithString: "")
    let dimensions = NSTextField(labelWithString: "")
    var representedID: UUID?

    init() {
        super.init(frame: .zero)
        thumbnail.imageScaling = .scaleProportionallyUpOrDown
        thumbnail.wantsLayer = true
        thumbnail.layer?.cornerRadius = 4
        thumbnail.layer?.masksToBounds = true
        stamp.font = .systemFont(ofSize: 12, weight: .medium)
        stamp.lineBreakMode = .byTruncatingTail
        dimensions.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        dimensions.textColor = .secondaryLabelColor
        for item in [thumbnail, stamp, dimensions] {
            addSubview(item)
            item.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            thumbnail.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            thumbnail.centerYAnchor.constraint(equalTo: centerYAnchor),
            thumbnail.widthAnchor.constraint(equalToConstant: 62),
            thumbnail.heightAnchor.constraint(equalToConstant: 44),
            stamp.leadingAnchor.constraint(equalTo: thumbnail.trailingAnchor, constant: 12),
            stamp.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stamp.bottomAnchor.constraint(equalTo: centerYAnchor, constant: -1),
            dimensions.leadingAnchor.constraint(equalTo: stamp.leadingAnchor),
            dimensions.topAnchor.constraint(equalTo: centerYAnchor, constant: 2),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

private final class ClipBrowser: NSWindow, NSTableViewDelegate, NSTableViewDataSource {
    var edit: ((CGImage, CGFloat) -> Void)?
    var pin: ((CGImage, CGFloat, NSPoint) -> Void)?
    var clear: (() -> Void)?
    var remove: ((UUID) -> Void)?
    private let store: ClipArchive
    private var entries: [ClipRecord] = []
    private let table = NSTableView()
    private let preview = NSImageView()
    private let headline = NSTextField(labelWithString: "")
    private let caption = NSTextField(labelWithString: "")
    private let placeholder = NSTextField(labelWithString: "")
    private let actions = NSStackView()
    private let clearButton = NSButton()
    private let local = NSTextField(labelWithString: "")
    private let thumbnails = NSCache<NSUUID, NSImage>()
    private var previewID: UUID?
    private var current: ClipRecord? {
        let row = table.selectedRow
        return entries.indices.contains(row) ? entries[row] : nil
    }

    private let shortDate: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd   HH:mm:ss"
        return f
    }()
    private let longDate = DateFormatter()

    init(_ store: ClipArchive) {
        self.store = store
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 922, height: 556),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        minSize = NSSize(width: 800, height: 398)
        isReleasedWhenClosed = false
        thumbnails.countLimit = 48
        setup()
        reloadLanguage()
        center()
        setFrameAutosaveName("JiePingPro2-History")
    }

    private func setup() {
        guard let box = contentView else { return }
        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        let list = NSScrollView()
        list.hasVerticalScroller = true
        list.autohidesScrollers = true
        list.drawsBackground = false
        let column = NSTableColumn(identifier: .init("clips"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.headerView = nil
        table.style = .sourceList
        table.backgroundColor = .clear
        table.rowHeight = 64
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = false
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.doubleAction = #selector(openRecord)
        list.documentView = table
        clearButton.isBordered = false
        clearButton.font = .systemFont(ofSize: 12)
        clearButton.imagePosition = .imageLeading
        clearButton.target = self
        clearButton.action = #selector(clearRecords)
        clearButton.isEnabled = false
        local.font = .systemFont(ofSize: 11)
        local.textColor = .secondaryLabelColor

        headline.font = .systemFont(ofSize: 18, weight: .semibold)
        headline.lineBreakMode = .byTruncatingMiddle
        headline.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        caption.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        caption.textColor = .secondaryLabelColor
        let stage = NSBox()
        stage.boxType = .custom
        stage.borderWidth = 1
        stage.borderColor = .separatorColor
        stage.fillColor = .controlBackgroundColor
        stage.cornerRadius = 10
        stage.titlePosition = .noTitle
        preview.imageScaling = .scaleProportionallyDown
        preview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        preview.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        placeholder.font = .systemFont(ofSize: 14, weight: .medium)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        actions.orientation = .horizontal
        actions.spacing = 8
        actions.isHidden = true
        for item in [sidebar, headline, caption, stage, preview, placeholder, actions] {
            item.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(item)
        }
        for item in [list, local, clearButton] {
            item.translatesAutoresizingMaskIntoConstraints = false
            sidebar.addSubview(item)
        }

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: box.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 250),
            list.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            list.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 8),
            list.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -48),
            local.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 18),
            local.centerYAnchor.constraint(equalTo: clearButton.centerYAnchor),
            clearButton.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -16),
            clearButton.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -15),
            headline.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: 24),
            headline.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -24),
            headline.topAnchor.constraint(equalTo: box.topAnchor, constant: 20),
            caption.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            caption.topAnchor.constraint(equalTo: headline.bottomAnchor, constant: 6),
            stage.leadingAnchor.constraint(equalTo: headline.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: headline.trailingAnchor),
            stage.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: 16),
            stage.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -68),
            preview.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 10),
            preview.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -10),
            preview.topAnchor.constraint(equalTo: stage.topAnchor, constant: 10),
            preview.bottomAnchor.constraint(equalTo: stage.bottomAnchor, constant: -10),
            placeholder.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
            actions.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            actions.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -18),
        ])
    }

    func reloadLanguage() {
        title = L("截图历史")
        longDate.dateFormat = L("yyyy 年 M 月 d 日  HH:mm:ss")
        clearButton.title = L("清空历史…")
        clearButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: L("清空历史"))
        local.stringValue = L("仅存本机")
        for item in actions.arrangedSubviews {
            actions.removeArrangedSubview(item)
            item.removeFromSuperview()
        }
        func add(_ title: String, _ icon: String, _ hint: String, _ action: Selector) {
            let button = NSButton(title: title, target: self, action: action)
            button.image = NSImage(systemSymbolName: icon, accessibilityDescription: title)
            button.imagePosition = .imageLeading
            button.toolTip = title + "  " + hint
            button.bezelStyle = .rounded
            actions.addArrangedSubview(button)
        }
        add(L("删除"), "trash", "⌫", #selector(removeRecord))
        let space = NSView()
        space.widthAnchor.constraint(equalToConstant: 8).isActive = true
        actions.addArrangedSubview(space)
        add(L("贴图"), "pin", "⌘P", #selector(pinRecord))
        add(L("另存为"), "square.and.arrow.down", "⌘S", #selector(saveRecord))
        add(L("复制"), "doc.on.doc", "⌘C", #selector(copyRecord))
        add(L("继续标注"), "pencil.tip", "↩", #selector(openRecord))

        if isVisible || !entries.isEmpty {
            previewID = nil
            populate(entries)
        } else {
            subtitle = ""
            headline.stringValue = ""
            caption.stringValue = ""
            placeholder.stringValue = L("正在读取本地截图…")
        }
    }

    override func close() {
        super.close()
        previewID = nil
        preview.image = nil
        thumbnails.removeAllObjects()
        entries = []
        table.reloadData()
    }

    func populate(_ newEntries: [ClipRecord]) {
        let oldIndex = table.selectedRow
        let oldID = current?.id
        entries = newEntries
        subtitle = entries.count == 1 ? L("1 张") : L("%@ 张", String(entries.count))
        clearButton.isEnabled = !entries.isEmpty
        if entries.isEmpty { thumbnails.removeAllObjects() }
        table.reloadData()
        if !entries.isEmpty {
            let selected = entries.firstIndex { $0.id == oldID } ?? min(entries.count - 1, max(0, oldIndex))
            table.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
            table.scrollRowToVisible(selected)
        }
        updatePreview()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }
    func tableViewSelectionDidChange(_ notification: Notification) { updatePreview() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let reuse = NSUserInterfaceItemIdentifier("clip")
        let view = (tableView.makeView(withIdentifier: reuse, owner: self) as? ClipRow) ?? ClipRow()
        view.identifier = reuse
        let entry = entries[row]
        view.representedID = entry.id
        view.stamp.stringValue = shortDate.string(from: entry.date)
        view.dimensions.stringValue = entry.dimensions
        view.toolTip = entry.title ?? longDate.string(from: entry.date)
        view.thumbnail.image = thumbnails.object(forKey: entry.id as NSUUID)
        if view.thumbnail.image == nil {
            store.read(entry, maxPixels: 144) { [weak self, weak view] cg in
                guard let cg, let self, self.isVisible,
                    view?.representedID == entry.id
                else { return }
                let thumb = ClipImage.display(cg, 2)
                self.thumbnails.setObject(thumb, forKey: entry.id as NSUUID)
                view?.thumbnail.image = thumb
            }
        }
        return view
    }

    private func updatePreview() {
        guard let entry = current else {
            previewID = nil
            preview.image = nil
            headline.stringValue = L("本地历史")
            caption.stringValue = L("开启历史记录后，已完成的截图会显示在这里。")
            placeholder.stringValue = L("暂无截图")
            actions.isHidden = true
            return
        }
        guard previewID != entry.id else { return }
        previewID = entry.id
        preview.image = nil
        headline.stringValue = entry.title ?? L("截图 · %@", shortDate.string(from: entry.date))
        caption.stringValue = L("%@    ·    %@ 像素", longDate.string(from: entry.date), entry.dimensions)
        actions.isHidden = false
        placeholder.stringValue = L("正在载入…")
        store.read(entry, maxPixels: 2048) { [weak self] cg in
            guard let self, self.previewID == entry.id else { return }
            self.placeholder.stringValue = cg == nil ? L("无法读取这张截图") : ""
            self.preview.image = cg.map { ClipImage.display($0, entry.scale) }
        }
    }

    private func withOriginal(_ block: @escaping (CGImage, CGFloat) -> Void) {
        guard let entry = current else { return }
        store.read(entry) { [weak self] image in
            guard self?.isVisible == true else { return }
            guard let image else {
                ClipImage.warn(CocoaError(.fileReadCorruptFile))
                return
            }
            block(image, entry.scale)
        }
    }

    @objc private func clearRecords() { clear?() }
    @objc private func removeRecord() {
        guard let entry = current, ClipImage.confirm(L("要删除这张截图吗？"), button: L("删除")) else { return }
        thumbnails.removeObject(forKey: entry.id as NSUUID)
        remove?(entry.id)
    }
    @objc private func copyRecord() { withOriginal(ClipImage.copy) }
    @objc private func saveRecord() { withOriginal { image, _ in ClipImage.save(image) } }
    @objc private func pinRecord() {
        withOriginal { [weak self] image, scale in
            guard let self else { return }
            let corner = self.convertPoint(
                toScreen: self.preview.convert(NSPoint(x: 0, y: self.preview.bounds.height), to: nil))
            self.pin?(image, scale, corner)
        }
    }
    @objc private func openRecord() {
        withOriginal { [weak self] image, scale in
            self?.close()
            self?.edit?(image, scale)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c": copyRecord()
            case "s": saveRecord()
            case "p": pinRecord()
            case "e": openRecord()
            case "w": performClose(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        switch event.keyCode {
        case 51, 117: removeRecord()
        case 36, 76: openRecord()
        case 53: performClose(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}
