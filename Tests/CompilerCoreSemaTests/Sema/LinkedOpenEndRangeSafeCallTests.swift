@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LinkedOpenEndRangeSafeCallTests {
    @Test
    func safeCallUsesTheSameTypedRangeABIAsDirectCall() throws {
        let ctx = try kirContext(from: """
            fun directDouble(r: OpenEndRange<Double>): Boolean = r.isEmpty()
            fun safeDouble(r: OpenEndRange<Double>?): Boolean? = r?.isEmpty()
            fun directFloat(r: OpenEndRange<Float>): Boolean = r.isEmpty()
            fun safeFloat(r: OpenEndRange<Float>?): Boolean? = r?.isEmpty()
            fun directInt(r: OpenEndRange<Int>): Boolean = r.isEmpty()
            fun safeInt(r: OpenEndRange<Int>?): Boolean? = r?.isEmpty()
            fun directDoubleContains(r: OpenEndRange<Double>, x: Double): Boolean = r.contains(x)
            fun safeDoubleContains(r: OpenEndRange<Double>?, x: Double): Boolean? = r?.contains(x)
            fun directFloatContains(r: OpenEndRange<Float>, x: Float): Boolean = r.contains(x)
            fun safeFloatContains(r: OpenEndRange<Float>?, x: Float): Boolean? = r?.contains(x)
            fun directIntContains(r: OpenEndRange<Int>, x: Int): Boolean = r.contains(x)
            fun safeIntContains(r: OpenEndRange<Int>?, x: Int): Boolean? = r?.contains(x)
            fun lexicalDirect(r: OpenEndRange<Double>): String {
                fun OpenEndRange<Double>.contains(v: String): String = v
                return r.contains("own")
            }
            fun lexicalSafe(r: OpenEndRange<Double>?): String? {
                fun OpenEndRange<Double>.contains(v: String): String = v
                return r?.contains("own")
            }
            """, bundledStdlibFiles: [
                "kotlin/ranges/OpenEndRange/OpenEndRange.kt",
                "kotlin/Comparable.kt",
                "kotlin/internal/Annotations.kt",
            ])
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let interner = ctx.interner
        let prefix = ["kotlin", "ranges", "OpenEndRange"].map(interner.intern)
        for member in ["contains", "isEmpty"] {
            let id = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern(member)]))
            let file = try #require(sema.symbols.sourceFileID(for: id))
            #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
            #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == id }.count == 6)
        }
        let functions = findAllKIRFunctions(in: kir)
        for (suffix, link) in [
            ("Double", "__kk_double_range_isEmpty"),
            ("Float", "__kk_float_range_isEmpty"),
            ("Int", "__kk_range_isEmpty"),
            ("DoubleContains", "__kk_double_range_contains"),
            ("FloatContains", "__kk_float_range_contains"),
            ("IntContains", "__kk_range_contains"),
        ] {
            for kind in ["direct", "safe"] {
                let name = kind + suffix
                let function = try #require(functions.first { interner.resolve($0.name) == name })
                let calls = function.body.enumerated().compactMap { index, instruction -> (Int, String, SymbolID?)? in
                    guard case let .call(symbol, callee, arguments, result, canThrow, thrownResult, _, _) = instruction else { return nil }
                    if interner.resolve(callee) == link {
                        #expect(arguments.count == (suffix.hasSuffix("Contains") ? 2 : 1), "\(name)")
                        #expect(result != nil && !canThrow && thrownResult == nil, "\(name)")
                    }
                    return (index, interner.resolve(callee), symbol)
                }
                let matched = calls.filter { $0.1 == link }
                #expect(matched.count == 1, "\(name): \(calls)")
                if kind == "safe" {
                    let branch = function.body.firstIndex {
                        if case .jumpIfNotNull = $0 { return true }
                        return false
                    }
                    #expect(branch != nil, "\(name)")
                    if let branch, let matched = matched.first {
                        #expect(branch < matched.0, "\(name)")
                    }
                }
                if suffix.hasPrefix("Double") || suffix.hasPrefix("Float") {
                    #expect(matched.allSatisfy { $0.2 == nil }, "\(name)")
                }
            }
        }
        for name in ["lexicalDirect", "lexicalSafe"] {
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            let calls = function.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "contains" else { return nil }
                return symbol
            }
            #expect(calls.count == 1, "\(name)")
            for symbol in calls {
                let signature = try #require(sema.symbols.functionSignature(for: symbol))
                #expect(signature.receiverType != nil)
                #expect(signature.parameterTypes == [sema.types.stringType])
                #expect(signature.returnType == sema.types.stringType)
                #expect(sema.symbols.symbol(symbol)?.fqName != prefix + [interner.intern("contains")])
                #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == symbol })
            }
        }
    }
}
