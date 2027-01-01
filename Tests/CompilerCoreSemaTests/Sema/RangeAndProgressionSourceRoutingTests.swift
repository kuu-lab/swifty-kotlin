@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct RangeNullableExtremaSourceRoutingTests {
    @Test func keepsSelectedUserExtensions() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.ranges
            class LongRange
            class CharRange
            """,
            """
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange

            fun LongRange.firstOrNull(): String = "custom-first"
            fun CharRange.lastOrNull(): String = "custom-last"
            fun runLong(range: LongRange): String = range.firstOrNull()
            fun runChar(range: CharRange): String = range.lastOrNull()
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (function, extensionName) in [("runLong", "firstOrNull"), ("runChar", "lastOrNull")] {
            let callee = ctx.interner.intern(extensionName)
            let selected = try #require(sema.symbols.lookup(fqName: [callee]))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == selected })
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                if case let .call(symbol, name, _, _, _, _, _, _) = instruction {
                    return symbol == selected && name == callee
                }
                return false
            })
        }
    }
}

struct RangeStepSourceRoutingTests {
    @Test func keepsSelectedCustomStepOverloads() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.ranges
            class LongProgression
            class CharRange
            """,
            """
            import kotlin.ranges.LongProgression
            import kotlin.ranges.CharRange

            fun LongProgression.step(label: String): String = label
            fun CharRange.step(label: String): String = label
            fun customLong(values: LongProgression): String = values.step("long")
            fun customChar(values: CharRange): String = values.step("char")
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let callee = ctx.interner.intern("step")
        let sourceCallees = Set(sema.symbols.lookupAll(fqName: [callee]))
        #expect(sourceCallees.count == 2)
        for function in ["customLong", "customChar"] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                if case let .call(.some(symbol), name, arguments, _, _, _, _, _) = instruction {
                    return sourceCallees.contains(symbol) && name == callee && arguments.count == 2
                }
                return false
            })
        }
        #expect(sourceCallees.isSubset(of: Set(sema.bindings.callBindings.values.map(\.chosenCallee))))
    }
}

extension RangeStepSourceRoutingTests {
    @Test
    func preservesWellTypedBootstrapRangeStepCalls() throws {
        let ctx = try kirContext(from: """
        fun ints(amount: Int) = (1..7).step(step = amount)
        fun longs(amount: Long) = (1L..7L).step(step = amount)
        fun longLiteral() = (1L..7L).step(2)
        fun chars(amount: Int) = ('a'..'g').step(step = amount)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let step = ctx.interner.intern("step")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> (ref: ExprID, offset: Int)? in
            let ref = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, _) = expr, name == step,
                  let range = ast.arena.exprRange(ref),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  sema.bindings.exprType(for: ref) != nil
            else { return nil }
            return (ref, range.start.offset)
        }.sorted { $0.offset < $1.offset }
        #expect(calls.count == 4)
        for (ref, progression) in zip(calls.map { $0.ref }, ["IntProgression", "LongProgression", "LongProgression", "CharProgression"]) {
            #expect(sema.bindings.isRangeExpr(ref))
            #expect(sema.bindings.isCharRangeExpr(ref) == (progression == "CharProgression"))
            let result = try #require(sema.bindings.exprType(for: ref))
            #expect(result != sema.types.errorType)
            if let nominal = sema.symbols.lookup(fqName: ["kotlin", "ranges", progression].map(ctx.interner.intern)) {
                guard case let .classType(classType) = sema.types.kind(of: result) else {
                    Issue.record("Expected an available progression nominal")
                    continue
                }
                #expect(classType.classSymbol == nominal)
            }
        }
    }

    @Test(arguments: [
        "fun wrongLabel() = (1..7).step(other = 2)",
        "fun wrongType() = (1..7).step(\"not an Int\")",
        "fun wrongCount() = (1..7).step()",
        "fun wrongWidth(amount: Int) = (1L..7L).step(amount)",
        "fun missingUnsigned() = (1u..7u).step(2)",
        "fun missingUnsignedLong() = (1uL..7uL).step(2L)",
    ])
    func diagnosesUnsupportedBootstrapRangeStepCalls(source: String) throws {
        _ = try semaContext(from: [source], expecting: [.error("KSWIFTK-SEMA-0024")])
    }
}

struct ProgressionExtremumScopeTests {
    @Test func scopedExtensionDoesNotChangePropertyOrPredicateResolution() throws {
        let ctx = try semaContext(from: """
        fun ULongProgression.first(): String = "custom"
        fun use(p: ULongProgression): String = p.first()
        fun property(p: ULongProgression): ULong = p.first
        fun predicate(p: ULongProgression): ULong = p.first { it > 0UL }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("first")
        let sameScope = try #require(sema.symbols.lookup(fqName: [name]))
        var matchingExpressions = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, callee, _, args, range) = expression,
                  callee == name,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            matchingExpressions += 1
            let id = ExprID(rawValue: Int32(index))
            if !ast.arena.isExplicitCall(id) {
                #expect(sema.bindings.exprType(for: id) == sema.types.ulongType)
                #expect(sema.bindings.callBinding(for: id)?.chosenCallee != sameScope)
            } else if args.isEmpty {
                #expect(sema.bindings.callBinding(for: id)?.chosenCallee == sameScope)
            } else {
                let predicate = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                #expect(predicate != sameScope)
                #expect(sema.bindings.exprType(for: id) == sema.types.ulongType)
            }
        }
        #expect(matchingExpressions == 3)
    }
}

@Suite
struct UnsignedRangeFoldDeclarationTests {
    @Test(arguments: ["UInt", "ULong"])
    func usesOrdinaryInlineIterableFold(typeName: String) throws {
        let two = typeName == "UInt" ? "2u" : "2uL"
        let ctx = try semaContext(from: """
        fun direct(r:\(typeName)Range):String {
            r.fold("s"){a,b -> if(b==\(two)) return "escape"; a}
            return "after"
        }
        fun indexed(r:\(typeName)Range):String {
            r.foldIndexed("s"){i,a,b -> if(i==1) return "escape"; a}
            return "after"
        }
        fun explicit(r:\(typeName)Range):String=r.fold<\(typeName),String>("s"){a,b->a}
        fun progression(r:\(typeName)Progression):String {
            r.fold("s"){a,b -> if(b==\(two)) return "escape"; a}
            return "after"
        }
        fun progressionIndexed(r:\(typeName)Progression):String {
            r.foldIndexed("s"){i,a,b -> if(i==1) return "escape"; a}
            return "after"
        }
        fun named(r:\(typeName)Range):String=r.fold(operation={a,b->a},initial="s")
        fun safe(r:\(typeName)Range?):String?=r?.fold("s"){a,b->a}
        fun local(r:\(typeName)Range):String {
            fun \(typeName)Range.fold(initial:String, operation:(String,\(typeName))->String):String = initial
            r.fold("s"){a,b -> if(b==\(two)) return "escape"; a}
            return "after"
        }
        """, expecting: [.error("KSWIFTK-SEMA-0042", count: 1)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var calls = 0
        var localCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, member, _, _, site), let .safeMemberCall(_, member, _, _, site):
                name = member
                range = site
            default: continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["fold", "foldIndexed"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let info = try #require(sema.symbols.symbol(binding.chosenCallee))
            if info.flags.contains(.localFunction) {
                #expect(!info.flags.contains(.inlineFunction))
                localCalls += 1
                continue
            }
            #expect(info.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", ctx.interner.resolve(name)])
            #expect(info.flags.contains(.inlineFunction))
            #expect(binding.substitutedTypeArguments.map(sema.types.renderType) == [typeName, "String"])
            #expect(binding.parameterMapping == (calls == 5 ? [0:1, 1:0] : [0:0, 1:1]))
            #expect(sema.bindings.exprType(for: id) == (calls == 6
                ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
            calls += 1
        }
        #expect(calls == 7)
        #expect(localCalls == 1)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0042"])
    }
}
