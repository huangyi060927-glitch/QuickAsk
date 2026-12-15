import AppKit
import Foundation

enum ScreenCapture {
    /// 调用系统交互式框选截图，返回 PNG 数据；用户按 Esc 取消时返回 nil。
    static func capture(completion: @escaping (Data?) -> Void) {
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
        process.arguments = ["-i", "-s", "-x", "-t", "png", file.path]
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
