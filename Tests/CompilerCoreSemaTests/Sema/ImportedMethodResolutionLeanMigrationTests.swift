@testable import CompilerCore
import Testing

@Suite
struct ImportedMethodResolutionLeanMigrationTests {
    private typealias Candidate = LeanParser.ImportedMethodCandidate
    private typealias Shape = LeanParser.ImportedMethodShape

    private let shape = Shape(arity: 1, isSuspend: false)
    private let suspended = Shape(arity: 1, isSuspend: true)
    private let twoParameters = Shape(arity: 2, isSuspend: false)

    @Test func compactResolutionDoesNotLoadSignatures() {
        let high = Candidate(
            symbol: SymbolID(rawValue: 9), compact: .function(shape, signature: "F1<Lcafé;,U>"), shellShape: shape
        )
        let low = Candidate(
            symbol: SymbolID(rawValue: 2), compact: .function(shape, signature: "F1<T31,U>"), shellShape: shape
        )
        let wrongSuspend = Candidate(
            symbol: SymbolID(rawValue: 1), compact: .function(suspended, signature: "F1<Lcafé;,U>"),
            shellShape: suspended
        )
        let wrongKind = Candidate(symbol: SymbolID(rawValue: 0), compact: .other, shellShape: nil)

        func resolve(_ candidates: [Candidate], _ signature: String?) -> SymbolID? {
            LeanParser.resolveImportedMethod(shape: shape, typeSignature: signature, candidates: candidates) { _ in
                Issue.record("Unexpected member materialization")
                return nil
            } mangle: { _ in
                Issue.record("Unexpected signature mangling")
                return ""
            }
        }

        #expect(resolve([wrongKind, wrongSuspend], nil) == nil)
        #expect(resolve([wrongSuspend, high], "F1<T4,U>") == high.symbol)
        #expect(resolve([high, low], "F1<Lcafe\u{301};,U>") == high.symbol)
        #expect(resolve([high, low], "") == low.symbol)
        #expect(resolve([high, low], nil) == low.symbol)
        let duplicateExact = Candidate(symbol: low.symbol, compact: high.compact, shellShape: shape)
        #expect(resolve([high, duplicateExact], "F1<Lcafé;,U>") == low.symbol)
    }

    @Test func materializedExactPrecedesCanonicalAndIndexedExact() {
        let canonical = Candidate(
            symbol: SymbolID(rawValue: 4), compact: .function(shape, signature: "F1<T7,T7>"), shellShape: shape
        )
        let exact = Candidate(symbol: SymbolID(rawValue: 11), compact: .absent, shellShape: nil)
        let indexedExact = Candidate(
            symbol: SymbolID(rawValue: 2), compact: .function(shape, signature: "F1<T9,T9>"), shellShape: shape
        )
        let rejectedShell = Candidate(symbol: SymbolID(rawValue: 1), compact: .absent, shellShape: suspended)
        let wrongArity = Candidate(symbol: SymbolID(rawValue: 3), compact: .absent, shellShape: nil)

        func resolve(includeExact: Bool, repeatTypeParameter: Bool = true) -> SymbolID? {
            var loads: [SymbolID] = []
            let result = LeanParser.resolveImportedMethod(
                shape: shape, typeSignature: "F1<T9,T9>",
                candidates: [exact, rejectedShell, indexedExact, canonical, wrongArity]
            ) { symbol in
                loads.append(symbol)
                if symbol == wrongArity.symbol { return twoParameters }
                if symbol == indexedExact.symbol || (symbol == exact.symbol && !includeExact) { return nil }
                return shape
            } mangle: { symbol in
                if symbol == exact.symbol { return "F1<T9,T9>" }
                #expect(symbol == canonical.symbol)
                return repeatTypeParameter ? "F1<T-7,T-7>" : "F1<T-7,T-6>"
            }
            #expect(loads == [exact.symbol, indexedExact.symbol, canonical.symbol, wrongArity.symbol])
            return result
        }

        #expect(resolve(includeExact: true) == exact.symbol)
        #expect(resolve(includeExact: false) == canonical.symbol)
        #expect(resolve(includeExact: false, repeatTypeParameter: false) == indexedExact.symbol)
    }

    @Test func canonicalMissUsesLowestLoadedSymbolThenLowestIndexedSymbol() {
        let high = Candidate(
            symbol: SymbolID(rawValue: 9), compact: .function(shape, signature: "F1<I,U>"), shellShape: shape
        )
        let low = Candidate(
            symbol: SymbolID(rawValue: 3), compact: .function(shape, signature: "F1<J,U>"), shellShape: shape
        )
        let mismatched = Candidate(symbol: SymbolID(rawValue: 2), compact: .other, shellShape: nil)

        for loadHigh in [true, false] {
            let selected = LeanParser.resolveImportedMethod(
                shape: shape, typeSignature: "F1<Z,U>", candidates: [high, mismatched, low]
            ) { symbol in
                if symbol == mismatched.symbol { return suspended }
                return symbol == high.symbol && loadHigh ? shape : nil
            } mangle: { symbol in
                #expect(symbol == high.symbol)
                return "F1<I,U>"
            }
            #expect(selected == (loadHigh ? high.symbol : low.symbol))
        }
    }

    @Test func aMemberLoadCanResolveItsOwnersLayoutRecursively() {
        let compact = Candidate(
            symbol: SymbolID(rawValue: 9), compact: .function(shape, signature: nil), shellShape: shape
        )
        let member = Candidate(symbol: SymbolID(rawValue: 2), compact: .absent, shellShape: nil)
        let selected = LeanParser.resolveImportedMethod(
            shape: shape, typeSignature: nil, candidates: [member]
        ) { _ in
            let nested = LeanParser.resolveImportedMethod(
                shape: shape, typeSignature: nil, candidates: [compact]
            ) { _ in
                Issue.record("Unexpected recursive member materialization")
                return nil
            } mangle: { _ in
                Issue.record("Unexpected recursive mangling")
                return ""
            }
            #expect(nested == compact.symbol)
            return shape
        } mangle: { _ in
            Issue.record("Unexpected signature mangling")
            return ""
        }
        #expect(selected == member.symbol)
    }
}
