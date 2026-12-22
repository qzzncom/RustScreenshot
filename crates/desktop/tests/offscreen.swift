// Exercise the actual NSH → C → Swift bridge without displaying a window,
// requesting permissions, reading the desktop, or registering shortcuts.
// Run with bash crates/desktop/tests/offscreen.sh from the workspace root.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let dark = CommandLine.arguments.contains("dark")
app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 628),
                      styleMask: [.borderless], backing: .buffered, defer: false)
var log = [[Int32]]()

// Reuse one Swift window, replacing only the NSH view. This mimics changing
// the application language with the console already on screen.
func verify(_ language: Int32) throws {
    let lang = ["zh-Hans", "zh-Hant", "en"][Int(language)]
    log.removeAll()
    let view = Unmanaged<NSView>.fromOpaque(jp_shell_open({ key, value in
        DispatchQueue.main.async { log.append([key, value]) }
    }, 4, 0, 0, 46, 50, 0, language)!).takeUnretainedValue()
    window.contentView = view
    window.isReleasedWhenClosed = false

    func tick() {
        let end = Date().addingTimeInterval(0.35)
        while Date() < end {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
    }

    func save(_ name: String) throws -> Data {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1360, pixelsHigh: 1256, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = view.bounds.size
        view.layer!.render(in: NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext)
        let png = bitmap.representation(using: .png, properties: [:])!
        let filename = name + "-" + lang + (dark ? "-dark" : "-light") + ".png"
        try png.write(to: URL(fileURLWithPath: "target/console-test/" + filename))
        return png
    }

    func click(_ x: CGFloat, _ y: CGFloat) {
        let location = NSPoint(x: x, y: 628-y)
        let hit = view.hitTest(location)!
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            if type == .leftMouseDown { hit.mouseDown(with: event) }
            else { hit.mouseUp(with: event) }
        }
    }

    tick()
    let before = try save("initial")
    click(110, 100)
    click(250, 114)
    click(500, 114)
    click(90, 191)
    click(280, 191)
    click(525, 191)
    click(450, 40)
    click(590, 40)
    click(310, 260)
    click(383, 260)
    click(455, 260)
    click(599, 260)
    click(527, 260)
    click(382, 360)
    click(262, 398)
    click(542, 436)
    click(482, 532)
    click(590, 315)
    tick()
    let expected: [[Int32]] = [[1, 0], [2, 0], [3, 0], [4, 0], [5, 0], [6, 0], [7, 0], [8, 0],
                               [10, 0], [10, 1], [10, 2], [10, 3], [10, 4], [11, 53], [12, 23], [13, 93], [15, 78], [14, 0]]
    precondition(log == expected, "Unexpected callbacks \(log)")
    jp_shell_update(2, 18, 32, 72, 90, 1)
    tick()
    let after = try save("mock-settings")
    precondition(before != after)
    precondition(log == expected, "Host sync must not trigger new actions")
    // Exercise actual live end stops, not only the percentage labels.
    click(171, 532)
    tick()
    click(569, 532)
    tick()
    precondition(Array(log.suffix(2)) == [[15, 0], [15, 100]], "Smoothing range \(log)")
    jp_shell_update(0, 0, 0, 46, 50, 0)
    tick()
    precondition(log.count == expected.count + 2)
    window.contentView = nil
    jp_shell_close()
    print("NSH \(lang) \(dark ? "dark" : "light") — \(expected.count) controls, host sync and both smoothing end stops OK")
}

for language: Int32 in 0...2 { try verify(language) }
