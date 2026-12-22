import AppKit
import ScreenCaptureKit

/// A separate, user-directed capture of a single window or display. The OS supplies the
/// authorized filter. The app discards it after one still image, including on failure.
final class NativePicker: NSObject, SCContentSharingPickerObserver {
    private var completion: ((Result<(CGImage, CGFloat)?, Error>) -> Void)?
    private var rendering = false
    func choose(_ completion: @escaping (Result<(CGImage, CGFloat)?, Error>) -> Void) {
        guard self.completion == nil else { return }
        self.completion = completion
        let picker = SCContentSharingPicker.shared
        var options = SCContentSharingPickerConfiguration()
        options.allowedPickerModes = [.singleWindow, .singleDisplay]
        options.allowsChangingSelectedContent = false
        picker.defaultConfiguration = options
        picker.add(self)
        picker.isActive = true
        picker.present()
    }
    private func finish(_ result: Result<(CGImage, CGFloat)?, Error>) {
        guard let callback = completion else { return }
        completion = nil
        rendering = false
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
        callback(result)
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { self.finish(.success(nil)) }
    }
    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { self.finish(.failure(error)) }
    }
    func contentSharingPicker(
        _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
    ) {
        Task { @MainActor in
            guard !self.rendering, self.completion != nil else { return }
            self.rendering = true
            let scale = CGFloat(filter.pointPixelScale)
            let cfg = SCStreamConfiguration()
            cfg.showsCursor = UserDefaults.standard.bool(forKey: "cursor")
            cfg.capturesAudio = false
            cfg.width = Int((filter.contentRect.width * scale).rounded())
            cfg.height = Int((filter.contentRect.height * scale).rounded())
            cfg.colorSpaceName = CGColorSpace.sRGB
            do {
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                self.finish(.success((image, scale)))
            } catch { self.finish(.failure(error)) }
        }
    }
}

extension AppController {
    func chooseCapture() {
        guard !busy, capture == nil else { return }
        busy = true
        console?.orderOut(nil)
        nativePicker.choose { [weak self] result in
            guard let self else { return }
            self.busy = false
            switch result {
            case .success(.some(let value)): self.importImage(value.0, value.1)
            case .success(nil): self.showConsole()
            case .failure(let error):
                self.showConsole()
                self.alert(L("系统选择器未能完成截图"), error.localizedDescription)
            }
        }
    }
    func choosePermission() {
        let box = NSAlert()
        box.messageText = L("选择本次截图方式")
        box.informativeText = L("可以通过 macOS 选择一个窗口或屏幕来标注。要使用一键框选、全屏和延时截图，请为截屏pro 2.0 开启录屏权限。")
        box.addButton(withTitle: L("用系统选择器"))
        box.addButton(withTitle: L("开启录屏权限…"))
        box.addButton(withTitle: L("取消"))
        NSApp.activate(ignoringOtherApps: true)
        switch box.runModal() {
        case .alertFirstButtonReturn: chooseCapture()
        case .alertSecondButtonReturn: requestAccess()
        default: break
        }
    }
}
