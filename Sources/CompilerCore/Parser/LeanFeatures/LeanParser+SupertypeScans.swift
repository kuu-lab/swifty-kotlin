import Foundation

extension LeanParser {
    private static let stepDelegateBracesEntry = featureSymbol("kswiftk_lean_parser_step_delegate_braces", as: StepDelegateBraces.self)

    private typealias StepDelegateBraces = @convention(c) (UInt8, UInt8, UInt8, UInt8) -> Int32

    struct DelegateExpressionBraceTracker {
        private let diagnostics: DiagnosticEngine?
        // Lean returns the tracker state in the low nibble and the stack edit in the high nibble.
        private var state: UInt8 = 0
        private var previous = TokenCode.other
        private var markers: [Bool] = []

        init(diagnostics: DiagnosticEngine?) {
            self.diagnostics = diagnostics
        }

        mutating func note(_ kind: TokenKind, atTopLevel: Bool) {
            guard state != 0 || (atTopLevel && kind == .softKeyword(.by)) else { return }
            let current: TokenCode = kind == .keyword(.try) ? .tryKeyword : controlFlowTokenCode(kind)
            let options: UInt8 = (atTopLevel ? 1 : 0) | (markers.last == true ? 2 : 0)
            guard let result = stepDelegateBracesEntry?(
                state, UInt8(previous.rawValue), UInt8(current.rawValue), options
            ), let next = UInt8(exactly: result) else {
                reportUnavailable(diagnostics, at: nil)
                return
            }
            switch next >> 4 {
            case 1: _ = markers.popLast()
            case 2: markers.append(false)
            case 3: markers.append(true)
            default: break
            }
            state = next & 15
            previous = current
        }

        mutating func reset() {
            state = 0
            previous = .other
            markers.removeAll(keepingCapacity: true)
        }

        var commaEndsSupertypeEntry: Bool { state & 2 == 0 }

        func braceContinuesDelegateExpression() -> Bool { state & 8 != 0 }
    }
}
