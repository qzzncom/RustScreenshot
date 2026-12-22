import AppKit

/// Shown next to the toolbar while placing a step or when a numbered circle is selected.
final class NumberPicker: NSView, NSTextFieldDelegate {
    override var isFlipped: Bool { true }
    private let caption = NSTextField(labelWithString: "")
    let entry = NSTextField()
    private var value = 1
    private var commit: (Int) -> Void
    private var down: InkButton!
    private var up: InkButton!
    private var changing = false
    private var wasSelected = false
    init(commit: @escaping (Int) -> Void) {
        self.commit = commit
        super.init(frame: .init(x: 0, y: 0, width: 258, height: 46))
        let glass = InkSurface.make(in: self, frame: bounds, radius: 23)
        caption.font = .systemFont(ofSize: 12, weight: .medium)
        caption.textColor = .white
        caption.frame = .init(x: 15, y: 14, width: 88, height: 20)
        glass.addSubview(caption)
        down = InkButton(L("编号减一"), symbol: "minus") { [weak self] in self?.step(-1) }
        down.frame = .init(x: 100, y: 6, width: 30, height: 34)
        glass.addSubview(down)
        entry.frame = .init(x: 131, y: 10, width: 48, height: 26)
        entry.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        entry.alignment = .center
        entry.isBezeled = true
        entry.bezelStyle = .roundedBezel
        entry.focusRingType = .none
        entry.usesSingleLineMode = true
        entry.toolTip = L("输入 1 至 999，回车确认")
        entry.delegate = self
        glass.addSubview(entry)
        up = InkButton(L("编号加一"), symbol: "plus") { [weak self] in self?.step(1) }
        up.frame = .init(x: 180, y: 6, width: 30, height: 34)
        glass.addSubview(up)
        let reset = InkButton(L("重置为 1"), symbol: "arrow.counterclockwise") { [weak self] in self?.apply(1) }
        reset.frame = .init(x: 215, y: 6, width: 34, height: 34)
        glass.addSubview(reset)
        update(number: 1, selected: false)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    func update(number: Int, selected: Bool) {
        value = number
        let title = selected ? L("当前编号") : L("下一个编号")
        caption.stringValue = title
        entry.setAccessibilityLabel(title)
        if entry.currentEditor() == nil || selected != wasSelected { entry.stringValue = String(number) }
        wasSelected = selected
        down.isEnabled = value > 1
        up.isEnabled = value < 999
    }
    func edit(startingWith digit: String? = nil) {
        window?.makeFirstResponder(entry)
        if let digit, let editor = entry.currentEditor() {
            editor.string = digit
            editor.selectedRange = NSRange(location: digit.utf16.count, length: 0)
        } else {
            entry.currentEditor()?.selectAll(nil)
        }
    }
    private func apply(_ number: Int) {
        guard !changing else { return }
        changing = true
        defer { changing = false }
        let valid = (1...999).contains(number)
        entry.stringValue = String(valid ? number : value)
        if !valid { NSSound.beep() }
        if valid && number != value { commit(number) }
        window?.makeFirstResponder(superview)
    }
    private var typed: Int? {
        Int((entry.currentEditor()?.string ?? entry.stringValue).trimmingCharacters(in: .whitespacesAndNewlines))
    }
    func step(_ delta: Int) {
        let base = typed.flatMap { (1...999).contains($0) ? $0 : nil } ?? value
        apply(min(999, max(1, base + delta)))
    }
    func finishEditing() {
        if entry.currentEditor() != nil { apply(typed ?? 0) }
    }
    func controlTextDidEndEditing(_ obj: Notification) {
        if !changing, entry.stringValue != String(value) { apply(Int(entry.stringValue) ?? 0) }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): apply(typed ?? 0)
        case #selector(NSResponder.cancelOperation(_:)): apply(value)
        case #selector(NSResponder.moveUp(_:)): step(1)
        case #selector(NSResponder.moveDown(_:)): step(-1)
        default: return false
        }
        return true
    }
}
