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

    public static func authoritativeTag(isHandlerSlot: Bool, uninitialized: Int?, isThis: Bool, stackKind: Int) -> Tag {
        requireLeanResult(tag(isHandlerSlot: isHandlerSlot, uninitialized: uninitialized, isThis: isThis, kindIsReference: false, stackKind: stackKind))
    }
}
