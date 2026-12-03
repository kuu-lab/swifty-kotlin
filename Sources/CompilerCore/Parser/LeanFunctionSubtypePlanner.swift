import Foundation

public enum LeanFunctionSubtypePlanner {
    public static func accepted(
        callableReferenceMismatch: Bool,
        countsEqual: Bool,
        suspendEqual: Bool,
        nullabilityOk: Bool,
        paramContravariant: [Bool],
        returnCovariant: Bool
    ) -> Bool {
        var flags: UInt64 = 0
        if callableReferenceMismatch { flags += 1 }
        if countsEqual { flags += 2 }
        if suspendEqual { flags += 4 }
        if nullabilityOk { flags += 8 }
        var input: [UInt64] = [flags, returnCovariant ? 1 : 0, UInt64(paramContravariant.count)]
        input.append(contentsOf: paramContravariant.map { $0 ? 1 : 0 })
        if let result = LeanParser.runScan(FunctionSubtypeInput(words: input)), result.valid != 0 {
            return result.accepted != 0
        }
        return fallback(
            callableReferenceMismatch: callableReferenceMismatch,
            countsEqual: countsEqual, suspendEqual: suspendEqual, nullabilityOk: nullabilityOk,
            paramContravariant: paramContravariant, returnCovariant: returnCovariant
        )
    }

    public static func fallback(
        callableReferenceMismatch: Bool,
        countsEqual: Bool,
        suspendEqual: Bool,
        nullabilityOk: Bool,
        paramContravariant: [Bool],
        returnCovariant: Bool
    ) -> Bool {
        !callableReferenceMismatch && countsEqual && suspendEqual && nullabilityOk
            && paramContravariant.allSatisfy { $0 } && returnCovariant
    }
}
