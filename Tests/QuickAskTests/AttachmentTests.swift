import AppKit
import Testing
@testable import QuickAskCore

@Suite struct AttachmentTests {
    @Test func initFromPNGData() throws {
        // 1x1 transparent PNG.
        let base64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        let data = try #require(Data(base64Encoded: base64))
        let attachment = try #require(Attachment(data: data))
        #expect(attachment.mime == "image/png")
        #expect(!attachment.data.isEmpty)
        #expect(attachment.image.size.width > 0)
    }

    @Test func invalidImageReturnsNil() {
        #expect(Attachment(data: Data("not an image".utf8)) == nil)
    }
}
