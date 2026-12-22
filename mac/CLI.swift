import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Arguments describe one invocation. No automation of, or communication
/// with, an already running copy of the menu bar app is required.
struct CaptureCLI {
    let command: String
    private(set) var region: CGRect?
    private(set) var accept = false
    private(set) var delay: Double = 0
    private(set) var screen: Int?
    private(set) var pin = false
    private var path: URL?
    private var raw = false
    private var clipboard = false
    private var geometry = false
    var hasActions: Bool { raw || clipboard || geometry || pin || path != nil }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static func parse(_ args: [String]) throws -> CaptureCLI? {
        guard let first = args.first else { return nil }
        if first.hasPrefix("--jp-") || first.hasPrefix("-psn_") || first.hasPrefix("-NS") {
            return nil
        }
        switch first {
        case "-v", "--version", "version":
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            print(L("截屏pro %@", version ?? "2.0.0"))
            exit(0)
        case "-h", "--help", "help":
            print(help)
            exit(0)
        case "full", "screen", "gui", "launcher", "config":
            break
        default:
            if first.hasPrefix("-") { return nil }
            throw Failure(L("无法识别命令「%@」，运行 jp2 --help 查看用法。", first))
        }

        var invocation = CaptureCLI(command: first == "launcher" ? "config" : first)
        var rest = args.dropFirst().makeIterator()
        while let word = rest.next() {
            let parts = word.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(parts[0])
            let inline = parts.count == 2 ? String(parts[1]) : nil
            func value() throws -> String {
                guard let token = inline ?? rest.next(), !token.isEmpty,
                    inline != nil || !token.hasPrefix("-")
                else {
                    throw Failure(L("%@ 需要参数。", key))
                }
                return token
            }
            if key == "-h" || key == "--help" {
                print(help)
                exit(0)
            }
            guard invocation.command != "config" else {
                throw Failure(L("请在「截屏pro 2.0」控制台中调整设置。"))
            }
            switch key {
            case "-p", "--path":
                let requested = try value()
                let url = URL(fileURLWithPath: (requested as NSString).expandingTildeInPath)
                if !url.hasDirectoryPath { _ = try fileFormat(url) }
                invocation.path = url
            case "-d", "--delay":
                guard let ms = Int(try value()), (0...86_400_000).contains(ms) else {
                    throw Failure(L("延时应为 0 至 86400000 之间的整数，单位为毫秒。"))
                }
                invocation.delay = Double(ms) / 1000
            case "-n", "--number":
                guard let index = Int32(try value()), index >= 0 else {
                    throw Failure(L("显示器编号应为从 0 开始的整数。"))
                }
                invocation.screen = Int(index)
            case "--region":
                invocation.region = try rectangle(try value())
            case "--last-region":
                guard inline == nil else { throw Failure(L("选项 --last-region 不接受参数。")) }
                guard let value = UserDefaults.standard.string(forKey: "lastRegion") else {
                    throw Failure(L("请先用截屏pro 2.0 框选并完成一次截图。"))
                }
                let last = NSRectFromString(value)
                guard !last.isEmpty, !last.isInfinite, !last.isNull,
                    [last.minX, last.minY, last.maxX, last.maxY].allSatisfy({ $0.isFinite })
                else {
                    throw Failure(L("上次选区无效，请重新框选。"))
                }
                invocation.region = last
            case "--upload", "-u":
                throw Failure(L("命令行仅支持本地输出，不会上传截图。"))
            default:
                guard inline == nil else { throw Failure(L("选项 %@ 不接受参数。", key)) }
                switch key {
                case "-s", "--accept-on-select": invocation.accept = true
                case "-c", "--clipboard": invocation.clipboard = true
                case "-r", "--raw": invocation.raw = true
                case "-g", "--print-geometry": invocation.geometry = true
                case "--pin": invocation.pin = true
                default: throw Failure(L("无法识别「%@」，运行 jp2 --help 查看用法。", word))
                }
            }
        }
        return invocation
    }

    /// Coordinates are logical points relative to the screen's top left.
    private static func rectangle(_ text: String) throws -> CGRect {
        let invalid = Failure(L("选区应写作 宽x高+横坐标+纵坐标，例如 600x320+40+80。"))
        guard let match = try text.wholeMatch(of: Regex(#"([0-9]+)[xX]([0-9]+)([+-][0-9]+)([+-][0-9]+)"#)) else {
            throw invalid
        }
        let values = match.output.dropFirst().compactMap { $0.substring.flatMap { Int32($0) } }
        guard values.count == 4, values[0] > 0, values[1] > 0 else { throw invalid }
        return CGRect(
            x: CGFloat(values[2]), y: CGFloat(values[3]),
            width: CGFloat(values[0]), height: CGFloat(values[1]))
    }

    private static func fileFormat(_ url: URL) throws -> UTType {
        switch url.pathExtension.lowercased() {
        case "", "png": return .png
        case "jpg", "jpeg": return .jpeg
        case "heic": return .heic
        case "tif", "tiff": return .tiff
        default: throw Failure(L("请选择已有文件夹或 PNG、JPEG、HEIC、TIFF 图片路径。"))
        }
    }

    private func outputFile(_ target: URL) -> URL {
        if target.hasDirectoryPath {
            let stamp = DateFormatter()
            stamp.locale = Locale(identifier: "en_US_POSIX")
            stamp.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
            let name = L("截屏pro %@ %@.png", stamp.string(from: Date()), String(UUID().uuidString.prefix(5)))
            return target.appendingPathComponent(name, isDirectory: false)
        }
        return target
    }

    /// Deliver to every explicitly requested destination, except pinning,
    /// which needs the hosting application to keep its event loop running.
    /// A true result suppresses the host's default copy-to-clipboard action.
    @discardableResult
    func deliver(_ image: CGImage, rect: CGRect) throws -> Bool {
        var cachedPNG: Data?
        func data(_ format: UTType) throws -> Data {
            if format == .png, let cachedPNG { return cachedPNG }
            let buffer = NSMutableData()
            guard let encoder = CGImageDestinationCreateWithData(buffer, format.identifier as CFString, 1, nil) else {
                throw Failure(L("未能创建图片编码器。"))
            }
            CGImageDestinationAddImage(encoder, image, nil)
            guard CGImageDestinationFinalize(encoder) else { throw Failure(L("图片编码失败。")) }
            let encoded = buffer as Data
            if format == .png { cachedPNG = encoded }
            return encoded
        }
        if let path {
            let file = outputFile(path)
            let encoded = try data(Self.fileFormat(file))
            do {
                try encoded.write(to: file, options: .withoutOverwriting)
            } catch {
                throw Failure(L("未能保存到 %@。%@", file.path, error.localizedDescription))
            }
        }
        if clipboard {
            let png = try data(.png)
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setData(png, forType: .png) else {
                throw Failure(L("未能写入剪贴板。"))
            }
        }
        if raw {
            try FileHandle.standardOutput.write(contentsOf: data(.png))
        } else if geometry {
            let box = rect.standardized
            let line = String(
                format: "%.0fx%.0f%+.0f%+.0f\n",
                Double(box.width), Double(box.height), Double(box.minX), Double(box.minY))
            try FileHandle.standardOutput.write(contentsOf: Data(line.utf8))
        }
        return hasActions
    }

    private static var help: String {
        [
            L("截屏pro 2.0 · Mac 命令行"), "",
            "jp2 gui      " + L("框选截图并使用标注工具"),
            "jp2 full     " + L("截取整个屏幕"),
            "jp2 screen   " + L("截取指定显示器，默认使用光标所在屏幕"),
            "jp2 config   " + L("打开控制台"), "",
            "-n, --number 0            " + L("显示器编号，从 0 开始"),
            "-d, --delay 3000          " + L("延时毫秒数"),
            "    --region 640x360+20+80  " + L("预设选区，左上角为原点，单位为逻辑点"),
            "    --last-region         " + L("使用 2.0 上次完成截图的选区"),
            "-s, --accept-on-select    " + L("选区确定后立即输出"),
            "-p, --path PATH           " + L("已有文件夹或新文件名，可用 PNG、JPEG、HEIC、TIFF"),
            "-c, --clipboard           " + L("复制到剪贴板"),
            "    --pin                 " + L("将截图悬浮置顶"),
            "-r, --raw                 " + L("向标准输出写 PNG 二进制，优先于 -g"),
            "-g, --print-geometry      " + L("向标准输出写 宽x高+横坐标+纵坐标"),
            "-h, --help                " + L("查看本页"),
            "-v, --version             " + L("查看版本"),
        ].joined(separator: "\n")
    }
}
