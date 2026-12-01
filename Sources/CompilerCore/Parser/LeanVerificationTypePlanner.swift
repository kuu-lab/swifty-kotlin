import Foundation

public enum LeanVerificationTypePlanner {
    public enum Tag {
        case top
        case uninitializedThis
        case uninitializedAt(Int)
        case typed(Int)
    }

    public static func tag(isHandlerSlot: Bool, uninitialized: Int?, isThis: Bool, kindIsReference: Bool, stackKind: Int) -> Tag? {
        guard let result = LeanParser.verificationTypeTag(isHandlerSlot: isHandlerSlot, uninitialized: uninitialized, isThis: isThis, kind: stackKind)
        else { return nil }
        switch result.tag {
        case 0: return .top
        case 6: return .uninitializedThis
        case 8: return .uninitializedAt(result.offset)
        default: return .typed(result.tag)
        }
    }

    public static func fallbackTag(isHandlerSlot: Bool, uninitialized: Int?, isThis: Bool, stackKind: Int) -> Tag {
        if isHandlerSlot { return .top }
        if let uninitialized {
            return isThis ? .uninitializedThis : .uninitializedAt(uninitialized)
        }
        return .typed(stackKind == 0 ? 1 : stackKind == 1 ? 2 : stackKind == 2 ? 3 : stackKind == 3 ? 4 : 7)
    }

    public static func authoritativeTag(isHandlerSlot: Bool, uninitialized: Int?, isThis: Bool, stackKind: Int) -> Tag {
        tag(isHandlerSlot: isHandlerSlot, uninitialized: uninitialized, isThis: isThis, kindIsReference: false, stackKind: stackKind)
            ?? fallbackTag(isHandlerSlot: isHandlerSlot, uninitialized: uninitialized, isThis: isThis, stackKind: stackKind)
    }
}
