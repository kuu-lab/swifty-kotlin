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
                if !suffix.hasPrefix("Int") {
                    let member = suffix.hasSuffix("Contains") ? "contains" : "isEmpty"
                    let selected = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern(member)]))
                    try checkDynamicFloatingCall(function, member: member, selected: selected,
                                                 interner: interner, safe: kind == "safe")
                    continue
                }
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
                let member = suffix.hasSuffix("Contains") ? "contains" : "isEmpty"
                let selected = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern(member)]))
                #expect(matched.allSatisfy { $0.2 == selected }, "\(name)")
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

    private func checkDynamicFloatingCall(
        _ function: KIRFunction, member: String, selected: SymbolID,
        interner: StringInterner, safe: Bool
    ) throws {
        let arity = member == "contains" ? 2 : 1
        let probes = function.body.enumerated().filter { _, instruction in
            guard case let .call(symbol, callee, args, result, canThrow, thrown, _, _) = instruction
            else { return false }
            return symbol == nil && interner.resolve(callee) == "__kk_floating_range_" + member + "_or_null"
                && args.count == arity && result != nil && !canThrow && thrown == nil
        }
        let virtuals = function.body.enumerated().filter { _, instruction in
            guard case let .virtualCall(symbol, _, _, args, result, canThrow, _, kind) = instruction,
                  case .itableDynamic = kind else { return false }
            return symbol == selected && args.count == arity - 1 && result != nil && canThrow
        }
        #expect(probes.count == 1 && virtuals.count == 1)
        let probe = try #require(probes.first)
        let virtual = try #require(virtuals.first)
        #expect(probe.offset < virtual.offset)
        if probe.offset < virtual.offset {
            #expect(function.body[(probe.offset + 1)..<virtual.offset].contains {
                if case .jumpIfEqual = $0 { return true }; return false
            })
        }
        #expect(!function.body.contains {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ["__kk_float_range_", "__kk_double_range_", "__kk_range_"].contains {
                interner.resolve(callee) == $0 + member
            }
        })
        if safe {
            let guardIndex = try #require(function.body.firstIndex {
                if case .jumpIfNotNull = $0 { return true }; return false
            })
            #expect(guardIndex < probe.offset)
        }
    }

    @Test
    func membershipUsesTheSameTypedRangeABIAsDirectCall() throws {
        let ctx = try kirContext(from: """
            fun doubleIn(r: OpenEndRange<Double>, x: Double): Boolean = x in r
            fun doubleNotIn(r: OpenEndRange<Double>, x: Double): Boolean = x !in r
            fun floatIn(r: OpenEndRange<Float>, x: Float): Boolean = x in r
            fun floatNotIn(r: OpenEndRange<Float>, x: Float): Boolean = x !in r
            fun integerIn(r: OpenEndRange<Int>, x: Int): Boolean = x in r
            fun whenDouble(r: OpenEndRange<Double>, x: Double): Boolean =
                when(x) { in r -> true; else -> false }
            fun lexical(r: OpenEndRange<Double>): Boolean {
                operator fun OpenEndRange<Double>.contains(v: String): Boolean = v == "own"
                return "own" in r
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
        let member = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("contains")]))
        let file = try #require(sema.symbols.sourceFileID(for: member))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == member }.count == 6)
        let functions = findAllKIRFunctions(in: kir)
        for (name, link) in [
            ("doubleIn", "__kk_double_range_contains"),
            ("doubleNotIn", "__kk_double_range_contains"),
            ("floatIn", "__kk_float_range_contains"),
            ("floatNotIn", "__kk_float_range_contains"),
            ("integerIn", "__kk_range_contains"),
            ("whenDouble", "__kk_double_range_contains"),
        ] {
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            if !name.hasPrefix("integer") {
                try checkDynamicFloatingCall(function, member: "contains", selected: member,
                                             interner: interner, safe: false)
                continue
            }
            let calls = function.body.compactMap { instruction -> (String, SymbolID?)? in
                guard case let .call(symbol, callee, arguments, result, canThrow, thrownResult, _, _) = instruction,
                      interner.resolve(callee).hasSuffix("_range_contains")
                else { return nil }
                #expect(arguments.count == 2, "\(name)")
                #expect(result != nil && !canThrow && thrownResult == nil, "\(name)")
                return (interner.resolve(callee), symbol)
            }
            #expect(calls.map { $0.0 } == [link], "\(name): \(calls)")
            #expect(calls.allSatisfy { $0.1 == member })
        }
        let lexical = try #require(functions.first { interner.resolve($0.name) == "lexical" })
        let local = lexical.body.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                  interner.resolve(callee) == "contains" else { return nil }
            return symbol
        }
        let selected = try #require(local.first)
        #expect(local.count == 1 && selected != member)
        #expect(sema.symbols.functionSignature(for: selected)?.parameterTypes == [sema.types.stringType])
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == selected })
    }
}
