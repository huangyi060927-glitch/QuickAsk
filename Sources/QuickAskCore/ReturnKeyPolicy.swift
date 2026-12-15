import Foundation

public enum ReturnKeyDisposition: Equatable {
    case passThrough
    case send
    case consume
}

/// 决定输入框里的 Return / 数字键盘 Enter 应该交给文本视图、发送消息，还是直接吞掉。
/// Shift/⌘/⌥/⌃ 组合和输入法组合过程一律交给系统处理。
public enum ReturnKeyPolicy {
    public static func disposition(sendOnReturn: Bool,
                                   keyCode: UInt16,
                                   isComposing: Bool,
                                   hasShift: Bool,
                                   hasCommand: Bool,
                                   hasOption: Bool,
                                   hasControl: Bool,
                                   hasContent: Bool) -> ReturnKeyDisposition {
        guard sendOnReturn, keyCode == 36 || keyCode == 76 else { return .passThrough }
        guard !isComposing, !hasShift, !hasCommand, !hasOption, !hasControl else {
            return .passThrough
        }
        return hasContent ? .send : .consume
    }
}
