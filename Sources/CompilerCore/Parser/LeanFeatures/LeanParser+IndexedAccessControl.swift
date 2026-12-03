import Foundation

enum LeanIndexedAccessStage: UInt8 {
    case start = 0, afterExpression, afterComma, finish, done
}

enum LeanIndexedAccessAction: UInt8 {
    case invalid = 0, parseExpression, consumeComma, finish, accept, reject
}

extension LeanParser {
    private typealias IndexedAccessStepCall = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64

    private static let indexedAccessStepEntry = featureSymbol(
        "kswiftk_lean_parser_indexed_access_step", as: IndexedAccessStepCall.self
    )

    static func indexedAccessStep(
        stage: LeanIndexedAccessStage,
        atClose: Bool,
        atComma: Bool,
        parseSucceeded: Bool,
        hasIndices: Bool,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> (LeanIndexedAccessAction, LeanIndexedAccessStage)? {
        guard let entry = indexedAccessStepEntry else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let packed = entry(
            stage.rawValue, atClose ? 1 : 0, atComma ? 1 : 0,
            parseSucceeded ? 1 : 0, hasIndices ? 1 : 0
        )
        let actionCode = packed % 256
        let stageCode = packed / 256
        guard packed != UInt64.max, stageCode <= UInt64(UInt8.max),
              let action = LeanIndexedAccessAction(rawValue: UInt8(actionCode)),
              let next = LeanIndexedAccessStage(rawValue: UInt8(stageCode))
        else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return (action, next)
    }
}
