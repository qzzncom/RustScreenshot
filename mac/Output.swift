import AppKit
import UniformTypeIdentifiers
import Vision

extension AppController {
    func save(_ image: CGImage, quick: Bool) throws -> URL? {
        let folder = defaults.string(forKey: "folder") ?? ""
        let base =
            folder.isEmpty
            ? FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first!
            : URL(fileURLWithPath: folder, isDirectory: true)
        let name = ExtraPreferences.suggestedName()
        var url = base.appendingPathComponent(name + ".png")
        if quick {
            let png = NSMutableData()
            guard let encoder = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
                throw Failure(L("PNG 编码器不可用"))
            }
            CGImageDestinationAddImage(encoder, image, nil)
            guard CGImageDestinationFinalize(encoder) else { throw Failure(L("快存编码失败")) }
            if FileManager.default.fileExists(atPath: url.path) {
                url = base.appendingPathComponent(name + "-" + UUID().uuidString.prefix(6) + ".png")
            }
            try (png as Data).write(to: url, options: .withoutOverwriting)
            return url
        }
        let panel = NSSavePanel()
        panel.directoryURL = base
        panel.nameFieldStringValue = name + ".png"
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let file = panel.url else { return nil }
        let type = UTType(filenameExtension: file.pathExtension) ?? .png
        try Pixels.export(image, to: file, type: type)
        return file
    }
    func openUsing(_ image: CGImage) throws -> URL? {
        let picker = NSOpenPanel()
        picker.prompt = L("打开截图")
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.allowedContentTypes = [.applicationBundle]
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let app = picker.url else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = dir.appendingPathComponent(ExtraPreferences.suggestedName() + ".png")
        try Pixels.export(image, to: file)
        NSWorkspace.shared.open([file], withApplicationAt: app, configuration: .init()) { _, error in
            if let error { DispatchQueue.main.async { self.alert(L("打开图片失败"), error.localizedDescription) } }
        }
        return file
    }
    func share(_ image: CGImage) {
        let picture = NSImage(cgImage: image, size: .zero)
        let picker = NSSharingServicePicker(items: [picture])
        sharePicker = picker
        if let button = status?.button, button.window != nil {
            picker.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        } else {
            showConsole()
            if let view = console?.contentView { picker.show(relativeTo: view.bounds, of: view, preferredEdge: .maxY) }
        }
    }
    func recognize(_ image: CGImage) {
        DispatchQueue.global(qos: .userInitiated).async {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages =
                AppLanguage.current == 1
                ? ["zh-Hant", "en-US", "zh-Hans"]
                : (AppLanguage.current == 2 ? ["en-US", "zh-Hans", "zh-Hant"] : ["zh-Hans", "en-US", "zh-Hant"])
            request.usesLanguageCorrection = true
            do {
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
                let result = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(
                    separator: "\n")
                DispatchQueue.main.async {
                    if result.isEmpty {
                        self.alert(L("没有识别到文字"))
                        return
                    }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result, forType: .string)
                }
            } catch {
                DispatchQueue.main.async { self.alert(L("无法识别文字"), error.localizedDescription) }
            }
        }
    }
    // No automatic uploads. The user must choose the service and confirm the selected image.
    func upload(_ image: CGImage) -> Bool {
        let client = defaults.string(forKey: "imgurID")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !client.isEmpty, client.allSatisfy({ $0.isLetter || $0.isNumber }) else {
            alert(L("尚未配置 Imgur"), L("请先在更多设置中填写自己的 Imgur Client ID。图片未上传。"))
            return false
        }
        let alert = NSAlert()
        alert.messageText = L("上传这张截图到 Imgur？")
        alert.informativeText = L("图片会发送至第三方，拿到链接的人都能查看。请先检查是否含有个人信息。")
        let preview = NSImageView(frame: NSRect(x: 0, y: 0, width: 360, height: 200))
        preview.imageScaling = .scaleProportionallyDown
        preview.image = NSImage(cgImage: image, size: .zero)
        alert.accessoryView = preview
        alert.addButton(withTitle: L("取消"))
        alert.addButton(withTitle: L("确认上传"))
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return false }
        let boundary = "JiePing" + UUID().uuidString
        var body = Data(
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"capture.png\"\r\nContent-Type: image/png\r\n\r\n"
                .utf8)
        body.append(data as Data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var req = URLRequest(url: URL(string: "https://api.imgur.com/3/image")!)
        req.httpMethod = "POST"
        req.setValue("Client-ID \(client)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        URLSession.shared.dataTask(with: req) { data, reply, error in
            DispatchQueue.main.async {
                guard let data, (reply as? HTTPURLResponse)?.statusCode == 200,
                    let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                    let fields = result["data"] as? [String: Any], let link = fields["link"] as? String
                else {
                    self.alert(L("未取得图片链接"), error?.localizedDescription ?? L("请检查 Imgur 服务及 Client ID。"))
                    return
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link, forType: .string)
                let deletion =
                    (fields["deletehash"] as? String).map { "\n" + L("删除地址请自行保存") + "\nhttps://imgur.com/delete/\($0)" }
                    ?? ""
                self.alert(L("图片链接已复制"), link + deletion)
            }
        }.resume()
        return true
    }
}
