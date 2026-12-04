import Foundation

extension LeanParser {
    private static let typeRefArgumentStepEntry = featureSymbol("kswiftk_lean_parser_type_ref_argument_step", as: TypeRefArgumentStep.self)

    private typealias TypeRefArgumentStep = @convention(c) (UInt8, UInt8) -> Int32

    enum TypeRefArgumentPhase: UInt8 {
        case opening = 0
        case firstArgument = 1
        case afterComma = 2
        case afterArgument = 3
    }

    enum TypeRefArgumentAction: Int32 {
        case reject = 0
        case opened = 1
        case close = 2
        case comma = 3
        case star = 4
        case invariant = 5
        case inProjection = 6
        case outProjection = 7
    }

    static func typeRefArgumentAction(
        for kind: TokenKind,
        phase: TypeRefArgumentPhase,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> TypeRefArgumentAction? {
        guard let typeRefArgumentStepCall = typeRefArgumentStepEntry else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let kindCode = UInt8(truncatingIfNeeded: tokenCode(kind).rawValue)
        let rawAction = typeRefArgumentStepCall(phase.rawValue, kindCode)
        guard let action = TypeRefArgumentAction(rawValue: rawAction) else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return action
    }
}
