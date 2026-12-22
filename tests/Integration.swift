import AppKit

extension AppController {
    func selfTest(_ dir: URL) {
        do {
            precondition(AppLanguage.resolve(0, preferred: ["zh-Hans-CN"]) == 0)
            precondition(AppLanguage.resolve(0, preferred: ["zh-HK"]) == 1)
            precondition(AppLanguage.resolve(0, preferred: ["zh-Hant-TW"]) == 1)
            precondition(AppLanguage.resolve(0, preferred: ["en-AU"]) == 2)
            precondition(AppLanguage.resolve(0, preferred: ["de-DE"]) == 2)
            precondition(AppLanguage.resolve(1, preferred: ["en-GB"]) == 0)
            precondition(AppLanguage.resolve(2, preferred: ["en-GB"]) == 1)
            precondition(AppLanguage.resolve(3, preferred: ["zh-Hans"]) == 2)
            precondition(
                AppLanguage.text("版本 %@（%@）", language: 2, arguments: ["2.0.0", "20007"]) == "Version 2.0.0 (20007)")
            precondition(AboutController.website.absoluteString == "https://qzzn.com/tools")
            print("PASS language selection, regional variants, placeholder order, About link")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            precondition(Self.launchAction(config: false, background: false, permission: true) == .region)
            precondition(Self.launchAction(config: false, background: false, permission: false) == .console)
            precondition(Self.launchAction(config: false, background: true, permission: true) == .idle)
            precondition(Self.launchAction(config: true, background: false, permission: true) == .console)
            let domain = "local.JiePingPro.Integration." + UUID().uuidString
            let prefs = UserDefaults(suiteName: domain)!
            prefs.set([3, 18, 28, 36], forKey: "ink")
            precondition(InkSettings.load(from: prefs) == [3, 18, 28, 36, 50])
            for percent in [0, 100, 61] {
                InkSettings.save([3, 18, 28, 36, percent], to: prefs)
                let restored = UserDefaults(suiteName: domain)!
                precondition(InkSettings.load(from: restored) == [3, 18, 28, 36, percent])
            }
            prefs.set(101, forKey: "pencilSmoothing")
            precondition(InkSettings.load(from: prefs) == [3, 18, 28, 36, 50])
            print(
                "PASS startup behavior, previous width and transparency, remembered smoothing and invalid preference fallback"
            )
            let size = CGSize(width: 1240, height: 760)
            let whole = CGRect(origin: .zero, size: size)
            let cg = Pixels.context(2480, 1520)!
            cg.scaleBy(x: 2, y: 2)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
            NSColor(inkRGB: 0xD2D9E1).setFill()
            whole.fill()
            func card(_ y: CGFloat, _ dark: Bool) {
                NSColor(inkRGB: dark ? 0x1D2028 : 0xFFFDFA).setFill()
                NSBezierPath(
                    roundedRect: NSRect(x: 94, y: 760 - y - 224, width: 1052, height: 224), xRadius: 28, yRadius: 28
                ).fill()
                func text(_ string: String, _ x: CGFloat, _ offset: CGFloat, _ pt: CGFloat, _ bold: Bool = false) {
                    let font = NSFont.systemFont(ofSize: pt, weight: bold ? .semibold : .regular)
                    let ink = NSColor(inkRGB: dark ? 0xEFF2F6 : 0x263047)
                    NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: ink]).draw(
                        at: NSPoint(x: x, y: 760 - y - offset - pt))
                }
                text(dark ? "夜间阅读" : "读书笔记", 179, 42, 26, true)
                text("找到关键词", 184, 128, 23)
                text("画出关系", 462, 128, 23)
                text("写下自己的理解", 734, 128, 23)
            }
            card(94, false)
            card(338, true)
            NSGraphicsContext.restoreGraphicsState()
            let original = cg.makeImage()!
            let frame = Frame(image: original, rect: whole)
            let view = try Canvas(
                input: frame, screen: whole, selected: nil, values: InkSettings.initial, color: 0x747DA5)
            let host = NSWindow(contentRect: whole, styleMask: .borderless, backing: .buffered, defer: false)
            host.isReleasedWhenClosed = false
            host.contentView = view
            host.makeFirstResponder(view)
            view.start(CGPoint(x: 60, y: 64))
            view.stop(CGPoint(x: 1180, y: 592))
            precondition(view.region == CGRect(x: 60, y: 64, width: 1120, height: 528))
            func stroke(_ tool: Int, _ rgb: UInt32, _ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
                view.performTool(tool)
                view.choose(rgb)
                view.start(CGPoint(x: x, y: y))
                view.stop(CGPoint(x: x2, y: y2))
            }
            for i in 0..<2 {
                let y = CGFloat(i * 244)
                stroke(7, 0xB67583, 143, 151 + y, 143, 151 + y)
                stroke(6, 0xFFDA79, 182, 245 + y, 306, 249 + y)
                stroke(3, 0x747DA5, 329, 244 + y, 421, 232 + y)
                stroke(5, 0x58988F, 434, 209 + y, 588, 257 + y)
                stroke(3, 0x747DA5, 603, 248 + y, 701, 228 + y)
                stroke(4, 0x967FA9, 716, 209 + y, 912, 262 + y)
                view.performTool(11)
                view.choose(0x648FAF)
                view.beginText(.init(x: 814, y: 139 + y))
                view.textEntry?.stringValue = "手账标注"
                view.commitText()
            }
            precondition(jp_count(view.h) == 14)
            let baseline = view.document.crop(view.documentRect)!
            precondition(baseline.width == 2240 && baseline.height == 1056)
            try Pixels.export(baseline, to: dir.appendingPathComponent("result.png"))
            func bytes() -> Data {
                let target = Pixels.rgba(view.document.crop(view.documentRect)!)!
                return Data(bytes: target.data!, count: target.bytesPerRow * target.height)
            }
            let marked = bytes()
            for i in 1...3 {
                view.adjust(i, 100)
                precondition(bytes() != marked)
                view.adjust(i, i == 3 ? 46 : 0)
                precondition(bytes() == marked)
            }
            view.performTool(15)
            precondition(jp_count(view.h) == 13 && bytes() != marked)
            view.performTool(16)
            precondition(jp_count(view.h) == 14 && bytes() == marked)
            view.performTool(0)
            view.start(.init(x: 143, y: 151), clicks: 2)
            precondition(view.textEntry?.stringValue == "1")
            view.textEntry?.stringValue = "28"
            view.commitText()
            precondition(jp_number(view.h) == 28 && bytes() != marked)
            view.performTool(15)
            precondition(bytes() == marked)
            view.start(.init(x: 836, y: 145), clicks: 2)
            precondition(view.textEntry?.stringValue == "手账标注")
            view.textEntry?.stringValue = "文字修改"
            view.commitText()
            precondition(jp_label_text(view.h).map { String(cString: $0) } == "文字修改" && bytes() != marked)
            view.performTool(15)
            precondition(bytes() == marked)
            view.start(.init(x: 143, y: 151))
            view.stop(.init(x: 158, y: 171))
            precondition(jp_index(view.h) == 0 && bytes() != marked)
            view.performTool(15)
            precondition(bytes() == marked)
            for t in [1, 2, 8, 9, 10] { stroke(t, 0xB67583, 125, 207, 280, 270) }
            precondition(jp_count(view.h) == 19)
            view.performTool(12)
            view.start(.init(x: 195, y: 232))
            view.stop(.init(x: 235, y: 232))
            precondition(jp_count(view.h) < 19)
            while jp_count(view.h) > 14 { view.performTool(15) }
            precondition(jp_count(view.h) == 14)
            view.performTool(7)
            view.choose(0x747DA5)
            // Glass and Metal are window-server surfaces. Export checks use the backing document.
            view.performTool(14)
            view.showWheel(.init(x: 700, y: 300))
            precondition(view.wheel != nil && !view.settings.isHidden)
            precondition(bytes() == marked)
            view.dismissWheel()
            let numbers = view.numbering
            precondition(!numbers.isHidden && !numbers.frame.intersects(view.tools.frame))
            precondition(!numbers.frame.intersects(view.settings.frame) && whole.contains(numbers.frame))
            precondition(jp_next_number(view.h) == 3 && numbers.entry.stringValue == "3")
            numbers.step(1)
            precondition(jp_next_number(view.h) == 4)
            numbers.edit(startingWith: "3")
            precondition(numbers.entry.currentEditor()?.string == "3")
            numbers.entry.currentEditor()?.string = "37"
            numbers.finishEditing()
            precondition(jp_next_number(view.h) == 37)
            let q = NSPoint(x: 1050, y: 245)
            view.start(q)
            view.stop(q)
            precondition(jp_number(view.h) == 0 && jp_next_number(view.h) == 38 && jp_count(view.h) == 15)
            let numbered = bytes()
            view.start(q)
            view.stop(q)
            precondition(jp_number(view.h) == 37 && numbers.entry.currentEditor()?.string == "37")
            numbers.entry.currentEditor()?.string = "8"
            numbers.finishEditing()
            precondition(jp_number(view.h) == 8 && jp_next_number(view.h) == 9 && bytes() != numbered)
            numbers.step(-1)
            precondition(jp_number(view.h) == 7)
            view.performTool(15)
            view.performTool(15)
            precondition(bytes() == numbered)
            view.performTool(15)
            precondition(jp_next_number(view.h) == 37 && bytes() == marked)
            view.performTool(16)
            precondition(jp_next_number(view.h) == 38 && bytes() == numbered)
            view.performTool(1)
            precondition(numbers.isHidden)
            print("PASS manual start, increment, click to edit, decrement, auto-advance, undo and redo")
            func allSliders(_ v: NSView) -> [NSSlider] {
                if let slider = v as? NSSlider { return [slider] }
                return v.subviews.flatMap(allSliders)
            }
            let sliders = allSliders(view.settings)
            precondition(sliders.count == 5)
            let smooth = sliders.first { $0.tag == 4 }!
            precondition(smooth.integerValue == 50 && smooth.isContinuous)
            view.modified = { values, _ in InkSettings.save(values, to: prefs) }
            func slide(_ level: Int) {
                smooth.integerValue = level
                precondition(smooth.sendAction(smooth.action, to: smooth.target))
                precondition(view.values == [2, 0, 0, 46, level] && InkSettings.load(from: prefs) == view.values)
            }
            slide(0)
            precondition(bytes() == numbered)
            view.start(.init(x: 200, y: 300))
            for n in 1...100 {
                let t = CGFloat(n)
                let jitter = 0.85 * sin(t * 1.62) + 0.75 * sin(t * 2.82) + 0.47 * cos(t * 0.77)
                view.drag(.init(x: 200 + t * 2, y: 300 + jitter))
            }
            view.stop(.init(x: 402, y: 300))
            let raw = bytes()
            slide(50)
            let mid = bytes()
            slide(100)
            let high = bytes()
            precondition(mid != raw)
            precondition(mid != high)
            precondition(high != raw)
            slide(0)
            precondition(bytes() == raw)
            slide(73)
            let next = try Canvas(
                input: frame, screen: whole, selected: whole,
                values: InkSettings.load(from: UserDefaults(suiteName: domain)!), color: 0x747DA5)
            precondition(allSliders(next.settings).first(where: { $0.tag == 4 })?.integerValue == 73)
            next.finish()
            prefs.removePersistentDomain(forName: domain)
            print(
                "PASS native slider 0/50/100, pencil-only redraw, exact restoration, second canvas remembers 73 percent"
            )
            view.finish()
            host.contentView = nil
            host.close()
            print(
                "PASS 2x drag selection, 12 tools, 14 layers, 3 live opacity groups, editable text and numbers, move/undo/redo, UI-free 2240x1056 crop"
            )
            exit(0)
        } catch {
            diagnostic(error.localizedDescription)
            exit(1)
        }
    }
}
