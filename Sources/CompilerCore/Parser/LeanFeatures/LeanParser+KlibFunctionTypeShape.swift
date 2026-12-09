import Foundation

extension LeanParser {
    static func klibFunctionTypeShape(_ classifierName: String) -> (arity: Int, isSuspend: Bool)? {
        let input = classifierName.utf16.map(UInt64.init)
        guard let result = runScan(KlibFunctionTypeShapeInput(units: input)) else {
            preconditionFailure("Lean Klib function type shape parsing is unavailable")
        }
        switch (result.status, result.isSuspend) {
        case (0, _):
            return nil
        case (1, 0):
            return (Int(result.arity), false)
        case (1, 1):
            return (Int(result.arity), true)
        default:
            preconditionFailure("Lean Klib function type shape parsing returned an invalid shape")
        }
    }
}
