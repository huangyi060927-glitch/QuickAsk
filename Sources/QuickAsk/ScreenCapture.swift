import AppKit
import Foundation

enum ScreenCaptureMode: String, CaseIterable, Identifiable {
    case region
    case window
    case fullScreen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .region: return "区域截图"
        case .window: return "窗口截图"
        case .fullScreen: return "整屏截图"
        }
    }

    var systemImage: String {
        switch self {
        case .region: return "viewfinder"
        case .window: return "macwindow"
        case .fullScreen: return "rectangle.inset.filled"
        }
    }
}

enum ScreenCapture {
    /// 调用系统截图（区域 / 窗口 / 整屏），返回 PNG 数据；取消时返回 nil。
    static func capture(mode: ScreenCaptureMode = .region,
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
        var arguments = ["-x", "-t", "png"]
        switch mode {
        case .region:
            arguments = ["-i", "-s"] + arguments
        case .window:
            arguments = ["-i", "-w"] + arguments
        case .fullScreen:
            break
        }
        arguments.append(file.path)
        process.arguments = arguments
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
}
