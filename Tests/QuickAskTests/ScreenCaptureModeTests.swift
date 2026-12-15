import AppKit
import Testing
@testable import QuickAskCore

@Suite struct ScreenCaptureModeTests {
    @Test func argumentsForEachCaptureMode() {
        let path = "/tmp/selection.png"
        #expect(ScreenCapture.arguments(for: .region, outputPath: path)
            == ["-i", "-s", "-x", "-t", "png", path])
        #expect(ScreenCapture.arguments(for: .window, outputPath: path)
            == ["-i", "-w", "-x", "-t", "png", path])
        #expect(ScreenCapture.arguments(for: .fullScreen, outputPath: path)
            == ["-x", "-t", "png", path])
    }

    @Test func modesExposeDistinctTitlesAndIcons() {
        #expect(ScreenCaptureMode.allCases == [.region, .window, .fullScreen])
        #expect(ScreenCaptureMode.region.title == "区域截图")
        #expect(ScreenCaptureMode.window.title == "窗口截图")
        #expect(ScreenCaptureMode.fullScreen.title == "整屏截图")
        #expect(Set(ScreenCaptureMode.allCases.map(\.systemImage)).count == 3)
    }
}
