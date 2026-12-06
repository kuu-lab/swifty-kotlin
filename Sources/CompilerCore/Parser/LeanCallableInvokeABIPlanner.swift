import Foundation

public enum LeanCallableInvokeABIPlanner {
    public enum Selection: Equatable, Sendable {
        case fallback
        case regular(arity: Int)
        case suspend(arity: Int)

        init?(family: UInt8, arity: UInt8) {
            switch family {
            case 0 where arity == 0:
                self = .fallback
            case 1 where arity <= 22:
                self = .regular(arity: Int(arity))
            case 2 where arity <= 6:
                self = .suspend(arity: Int(arity))
            default:
                return nil
            }
        }

        public var runtimeName: String? {
            switch self {
            case .fallback:
                nil
            case .regular(let arity) where arity == 0:
                "kk_function_invoke_0"
            case .regular(let arity) where arity == 1:
                "kk_function_invoke"
            case .regular(let arity) where arity >= 2 && arity <= 22:
                "kk_function_invoke_\(arity)"
            case .suspend(let arity) where arity == 0:
                "kk_suspend_function_invoke_0"
            case .suspend(let arity) where arity == 1:
                "kk_suspend_function_invoke"
            case .suspend(let arity) where arity >= 2 && arity <= 6:
                "kk_suspend_function_invoke_\(arity)"
            default:
                nil
            }
        }
    }

    public static func selection(
        contextReceiverCount: Int,
        valueParameterCount: Int,
        hasExtensionReceiver: Bool,
        isSuspend: Bool
    ) -> Selection? {
        guard let contextCount = UInt64(exactly: contextReceiverCount),
              let parameterCount = UInt64(exactly: valueParameterCount),
              let output = LeanParser.callableInvokeABISelection(
                  contextReceiverCount: contextCount,
                  valueParameterCount: parameterCount,
                  hasExtensionReceiver: hasExtensionReceiver ? 1 : 0,
                  isSuspend: isSuspend ? 1 : 0
              )
        else { return nil }
        return Selection(family: output.family, arity: output.arity)
    }

    public static func authoritativeSelection(
        contextReceiverCount: Int,
        valueParameterCount: Int,
        hasExtensionReceiver: Bool,
        isSuspend: Bool
    ) -> Selection {
        requireLeanResult(selection(
            contextReceiverCount: contextReceiverCount,
            valueParameterCount: valueParameterCount,
            hasExtensionReceiver: hasExtensionReceiver,
            isSuspend: isSuspend
        ))
    }
}
