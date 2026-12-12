@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalFunctionCaptureExpansionTests {
    @Test
    func expandsInDiscoveryOrderWithSignedBindingPriorityAndFallback() {
        let first = SymbolID(rawValue: 1)
        let second = SymbolID(rawValue: 2)
        let nested = SymbolID(rawValue: 3)
        let delegate = SymbolID(rawValue: -3)
        let local = SymbolID(rawValue: -2)
        let fallback = SymbolID(rawValue: -1)
        let transitive = SymbolID(rawValue: 4)
        let firstValue = KIRExprID(rawValue: 10)
        let secondValue = KIRExprID(rawValue: 11)
        let nestedValue = KIRExprID(rawValue: 12)
        let delegateValue = KIRExprID(rawValue: 13)
        let localValue = KIRExprID(rawValue: 14)
        let fallbackValue = KIRExprID(rawValue: 15)
        let unmappedValue = KIRExprID(rawValue: 16)
        let transitiveValue = KIRExprID(rawValue: 17)
        let localValues = [
            first: firstValue, second: secondValue, nested: nestedValue,
            SymbolID(rawValue: Int32.max): delegateValue,
            SymbolID(rawValue: Int32.min): localValue, local: localValue,
            transitive: transitiveValue,
        ]
        let delegateStorage = [SymbolID(rawValue: -7): delegateValue, delegate: delegateValue]
        let arguments = [
            first: [nestedValue, delegateValue, fallbackValue, firstValue, unmappedValue],
            second: [localValue, nestedValue, fallbackValue, delegateValue],
            nested: [secondValue, transitiveValue],
        ]
        let references = [
            delegateValue: SymbolID(rawValue: 30),
            localValue: SymbolID(rawValue: 31),
            fallbackValue: fallback,
        ]

        let captures = LeanLocalFunctionCaptureExpansion.expand(
            [first, second, first], localValues: localValues, delegateStorage: delegateStorage,
            captureArguments: { symbol, _ in arguments[symbol] ?? [] },
            symbolReference: { references[$0] }
        )

        #expect(captures == [first, second, first, nested, delegate, fallback, local, transitive])
    }

    @Test
    func recursiveCallInsideStoredLambdaReceivesLocalFunctionCapture() throws {
        let context = try kirContext(from: """
        fun host(seed: Int): Int {
            fun descend(n: Int): Int {
                if (n == 0) return seed
                val again: (Int) -> Int = { next -> descend(next) }
                return again(n - 1)
            }
            return descend(2)
        }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let lambda = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  context.interner.resolve(function.name).hasPrefix("kk_lambda_")
            else { return nil }
            return function
        }.first)
        let recursiveCallArguments = try #require(lambda.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  context.interner.resolve(callee) == "descend"
            else { return nil }
            return arguments
        }.first)
        #expect(recursiveCallArguments.count == 2)
        #expect(module.arena.lambdaCaptureArgsBySymbol[lambda.symbol]?.count == 2)
    }
}
