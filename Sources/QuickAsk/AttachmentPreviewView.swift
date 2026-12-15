import AppKit
import QuickAskCore
import SwiftUI

struct AttachmentPreviewView: View {
    let attachment: Attachment
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("图片预览")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("关闭") {
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("关闭图片预览")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            ScrollView([.horizontal, .vertical]) {
                Image(nsImage: attachment.image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: 900, maxHeight: 640)
                    .padding(16)
            }
        }
        .frame(width: 720, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityLabel("图片预览")
    }
}
