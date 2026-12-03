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
        guard let scanCall = functionTypeCallableReceiverEntry else { return nil }
        var input = tokenKinds.map(functionTypeCallableReceiverWord)
        input.insert(UInt64(input.count), at: 0)
        var output = [UInt64.max, UInt64.max]
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                scanCall(
                    inputBuffer.baseAddress!, inputBuffer.count,
                    outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard written == 2, output[0] <= 1, output[1] != UInt64.max,
              output[1] <= UInt64(Int.max)
        else { return nil }
        return FunctionTypeCallableReceiverScan(matched: output[0] == 1, closeIndex: Int(output[1]))
    }
}
