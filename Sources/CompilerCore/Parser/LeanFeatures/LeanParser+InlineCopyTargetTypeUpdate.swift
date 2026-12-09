import Foundation

extension LeanParser {
    enum InlineCopyTargetTypeDecision: Equatable {
        case keep
        case setTargetType
        case rebindTarget
    }

    private static let inlineCopyTargetTypeUpdateEntry = featureSymbol(
        "kswiftk_lean_parser_inline_copy_target_type_update", as: WordPlan.self
    )

    static func inlineCopyTargetTypeUpdate(
        isUnitPlaceholder: Bool,
        sourceIsUnit: Bool,
        sourceMatchesInlineReturn: Bool,
        targetHasExpression: Bool,
        targetHasType: Bool,
        targetTypeMatchesSource: Bool
    ) -> InlineCopyTargetTypeDecision? {
        guard let entry = inlineCopyTargetTypeUpdateEntry else { return nil }
        let input: [UInt64] = [
            isUnitPlaceholder ? 1 : 0,
            sourceIsUnit ? 1 : 0,
            sourceMatchesInlineReturn ? 1 : 0,
            targetHasExpression ? 1 : 0,
            targetHasType ? 1 : 0,
            targetTypeMatchesSource ? 1 : 0,
        ]
        var output: [UInt64] = [UInt64.max]
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written == 1 else { return nil }
        switch output[0] {
        case 0: return .keep
        case 1: return .setTargetType
        case 2: return .rebindTarget
        default: return nil
        }
    }
}
