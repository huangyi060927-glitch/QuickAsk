import AppKit
import Foundation

public enum ScreenCaptureMode: String, CaseIterable, Identifiable {
    case region
    case window
    case fullScreen

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .region: return "区域截图"
        case .window: return "窗口截图"
        case .fullScreen: return "整屏截图"
        }
    }

    public var systemImage: String {
        switch self {
        case .region: return "viewfinder"
        case .window: return "macwindow"
        case .fullScreen: return "rectangle.inset.filled"
        }
    }
}

public enum ScreenCapture {
    /// 调用系统截图（区域 / 窗口 / 整屏），返回 PNG 数据；取消时返回 nil。
    public static func capture(mode: ScreenCaptureMode = .region,
                               completion: @escaping (Data?) -> Void) {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("QuickAsk-\(UUID().uuidString)", isDirectory: true)
        let file = dir.appendingPathComponent("selection.png")

        do {
            try fm.createDirectory(at: dir,
                                   withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        } catch {
            completion(nil)
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = arguments(for: mode, outputPath: file.path)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in
            let data = try? Data(contentsOf: file)
            try? fm.removeItem(at: dir)
            DispatchQueue.main.async { completion(data) }
        }

        do {
            try process.run()
        } catch {
            try? fm.removeItem(at: dir)
            completion(nil)
        }
    }

    /// 截图模式对应的 screencapture 参数。抽出来便于回归测试各模式。
    static func arguments(for mode: ScreenCaptureMode, outputPath: String) -> [String] {
        var arguments = ["-x", "-t", "png"]
        switch mode {
        case .region:
            arguments = ["-i", "-s"] + arguments
        case .window:
            arguments = ["-i", "-w"] + arguments
        case .fullScreen:
            break
        }
        arguments.append(outputPath)
        return arguments
    }
}
