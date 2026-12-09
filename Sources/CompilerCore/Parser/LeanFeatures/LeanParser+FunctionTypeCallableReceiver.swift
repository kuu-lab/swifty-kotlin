import Foundation

extension LeanParser {
    struct FunctionTypeCallableReceiverScan {
        let matched: Bool
        let closeIndex: Int
    }

    private static let functionTypeCallableReceiverEntry = featureSymbol(
        "kswiftk_lean_parser_function_type_callable_receiver", as: FunctionTypeCallableReceiverPlan.self
    )

    private typealias FunctionTypeCallableReceiverPlan = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static func functionTypeCallableReceiverWord(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lParen): return 1
        case .symbol(.rParen): return 2
        case .symbol(.lBrace): return 4
        case .symbol(.rBrace): return 8
        case .symbol(.lessThan): return 16
        case .symbol(.greaterThan): return 32
        case .symbol(.arrow): return 64
        case .symbol(.question): return 128
        case .symbol(.doubleColon): return 256
        default: return 0
        }
    }

    /// Runs the Lean function-type callable-reference receiver lookahead.
    /// Input is the token suffix beginning at the candidate receiver start.
    static func functionTypeCallableReceiverScan(
        tokenKinds: some Sequence<TokenKind>
    ) -> FunctionTypeCallableReceiverScan? {
        let tokens = tokenKinds.map(functionTypeCallableReceiverWord)
        guard let result = runScan(FunctionTypeCallableReceiverInput(tokens: tokens)),
              result.closeIndex <= UInt64(Int.max)
        else { return nil }
        return FunctionTypeCallableReceiverScan(matched: result.matched, closeIndex: Int(result.closeIndex))
    }
}
