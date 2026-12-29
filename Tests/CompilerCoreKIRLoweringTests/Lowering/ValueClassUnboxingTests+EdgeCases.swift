#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension ValueClassUnboxingTests {

    @Test
    func testValueClassWithStringPayload() throws {
        let source = """
        value class Name(val raw: String)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let nameSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("Name")
        }))
        #expect(nameSymbol.flags.contains(.valueType), "value class with String payload should have valueType flag")

        let underlyingType = sema.symbols.valueClassUnderlyingType(for: nameSymbol.id)
        #expect(underlyingType != nil, "value class with String payload should record an underlying type")
        if let underlyingType {
            if case .stringStruct = sema.types.kind(of: underlyingType) {
            } else {
                Issue.record("Expected underlying type to be String, got \(sema.types.kind(of: underlyingType))")
            }
        }
    }

    @Test
    func testValueClassWithLongPayload() throws {
        let source = """
        value class Timestamp(val epochMillis: Long)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let tsSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("Timestamp")
        }))
        #expect(tsSymbol.flags.contains(.valueType), "value class with Long payload should have valueType flag")

        let underlyingType = sema.symbols.valueClassUnderlyingType(for: tsSymbol.id)
        #expect(underlyingType != nil, "value class with Long payload should record an underlying type")
        if let underlyingType {
            if case .primitive(.long, _) = sema.types.kind(of: underlyingType) {
            } else {
                Issue.record("Expected underlying type to be Long, got \(sema.types.kind(of: underlyingType))")
            }
        }
    }

    @Test
    func testValueClassWithDoublePayload() throws {
        let source = """
        value class Celsius(val degrees: Double)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let celsiusSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("Celsius")
        }))
        #expect(celsiusSymbol.flags.contains(.valueType), "value class with Double payload should have valueType flag")

        let underlyingType = sema.symbols.valueClassUnderlyingType(for: celsiusSymbol.id)
        #expect(underlyingType != nil, "value class with Double payload should record an underlying type")
        if let underlyingType {
            if case .primitive(.double, _) = sema.types.kind(of: underlyingType) {
            } else {
                Issue.record("Expected underlying type to be Double, got \(sema.types.kind(of: underlyingType))")
            }
        }
    }

    @Test
    func testValueClassLoweringEdgeCases() throws {
        let sources = [
            """
            package valueclass.edge0
            value class Name(val raw: String)

            fun greet(n: Name): String = n.raw
            """,
            """
            package valueclass.edge1
            value class ConcreteMeter(val amount: Int)

            fun getAmount(m: ConcreteMeter): Int = m.amount
            """,
            """
            package valueclass.edge2
            value class MemberMeter(val amount: Int) {
                fun doubled(): Int = amount * 2
            }

            fun compute(): Int {
                val m = MemberMeter(5)
                return m.doubled()
            }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runToLowering(ctx)

            for path in paths {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "Shared value-class fixture should have no errors for \(path): \(errors.map(\.message))")
            }

            let module = try #require(ctx.kir)
            let sema = try #require(ctx.sema)
            let interner = ctx.interner
            let nameSymbol = try #require(sema.symbols.allSymbols().first { symbol in
                symbol.kind == .class && symbol.name == interner.intern("Name")
            })
            let kkObjectNew = LoweringTestRuntime.callee("object_new", interner: interner)

            var hasNameValueClassAlloc = false
            for function in findAllKIRFunctions(in: module) {
                for instruction in function.body {
                    if case let .call(_, callee, _, result, _, _, _, _ ) = instruction,
                       callee == kkObjectNew,
                       let result,
                       let resultType = module.arena.exprType(result),
                       case let .classType(classType) = sema.types.kind(of: resultType),
                       classType.classSymbol == nameSymbol.id
                    {
                        hasNameValueClassAlloc = true
                    }
                }
            }

            #expect(!hasNameValueClassAlloc, "String-payload value class should not allocate a heap object after lowering")
            #expect(module.stage == .abiLowered)

            let concreteMeter = try #require(sema.symbols.allSymbols().first {
                $0.kind == .class && $0.name == interner.intern("ConcreteMeter")
            })
            let memberMeter = try #require(sema.symbols.allSymbols().first {
                $0.kind == .class && $0.name == interner.intern("MemberMeter")
            })
            let functions = findAllKIRFunctions(in: module)
            let arrayGet = LoweringTestRuntime.callee("array_get_inbounds", interner: interner)
            for (functionName, owner) in [("greet", nameSymbol.id), ("getAmount", concreteMeter.id)] {
                let function = try #require(functions.first { $0.name == interner.intern(functionName) })
                #expect(!function.body.isEmpty)
                #expect(!function.body.contains { instruction in
                    guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                          callee == arrayGet, arguments.count == 2,
                          let receiverType = module.arena.exprType(arguments[0]),
                          case let .classType(classType) = sema.types.kind(of: receiverType)
                    else { return false }
                    return classType.classSymbol == owner
                }, "A concrete value-class field read must not access the boxed object")
            }
            let compute = try #require(functions.first { $0.name == interner.intern("compute") })
            #expect(!compute.body.isEmpty)
            #expect(!compute.body.contains { instruction in
                guard case let .call(symbol, callee, _, result, _, _, _, _) = instruction else { return false }
                if let symbol, sema.symbols.symbol(symbol)?.kind == .constructor,
                   sema.symbols.parentSymbol(for: symbol) == memberMeter.id {
                    return true
                }
                guard callee == kkObjectNew, let result,
                      let resultType = module.arena.exprType(result),
                      case let .classType(classType) = sema.types.kind(of: resultType)
                else { return false }
                return classType.classSymbol == memberMeter.id
            }, "The field-only MemberMeter constructor and allocation must be elided")
        }
    }

    @Test
    func testJvmInlineAnnotationIsInertBeyondValueTypeFlag() throws {
        let sourceWithAnnotation = """
        @JvmInline
        value class UserId(val raw: Int)
        """
        let sourceWithout = """
        value class UserId(val raw: Int)
        """
        let ctxWith = makeContextFromSource(sourceWithAnnotation, includeStdlib: true)
        let ctxWithout = makeContextFromSource(sourceWithout, includeStdlib: true)
        try runSema(ctxWith)
        try runSema(ctxWithout)

        let semaWith = try #require(ctxWith.sema)
        let semaWithout = try #require(ctxWithout.sema)

        let symWith = try #require(semaWith.symbols.allSymbols().first(where: {
            $0.kind == .class && $0.name == ctxWith.interner.intern("UserId")
        }))
        let symWithout = try #require(semaWithout.symbols.allSymbols().first(where: {
            $0.kind == .class && $0.name == ctxWithout.interner.intern("UserId")
        }))

        #expect(symWith.flags.contains(.valueType))
        #expect(symWithout.flags.contains(.valueType))
        #expect(
            symWith.flags.contains(.valueType) == symWithout.flags.contains(.valueType),
            "@JvmInline should not introduce extra SymbolFlags beyond valueType"
        )
    }

    @Test
    func testValueClassWithZeroParamsEmitsDiagnostic() throws {
        let source = """
        value class Empty()
        """
        _ = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-0070", containing: "exactly one primary constructor parameter")],
            includeStdlib: true
        )
    }

    @Test
    func testValueClassWithThreeParamsEmitsDiagnostic() throws {
        let source = """
        value class Triple(val a: Int, val b: String, val c: Long)
        """
        _ = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-0070", containing: "exactly one primary constructor parameter")],
            includeStdlib: true
        )
    }

    @Test
    func testJvmInlineValueClassWithTwoParamsEmitsDiagnostic() throws {
        let source = """
        @JvmInline value class V(val x: Int, val y: Int)
        """
        _ = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-0070", containing: "exactly one primary constructor parameter")],
            includeStdlib: true
        )
    }

    @Test
    func testNestedJvmInlineValueClassWithTwoParamsEmitsDiagnostic() throws {
        let source = """
        class Outer {
            @JvmInline value class V(val x: Int, val y: Int)
            @JvmInline value class Empty()
            @JvmInline value class Single(val x: Int)
        }
        """
        _ = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-0070", containing: "exactly one primary constructor parameter", count: 2)],
            includeStdlib: true
        )
    }

    @Test
    func testJvmInlineValueClassWithOneParamIsAccepted() throws {
        let source = """
        @JvmInline value class V(val x: Int)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            !errors.contains(where: { $0.message.contains("primary constructor parameter") }),
            "single-param @JvmInline value class must not hit the arity diagnostic, got: \(errors)"
        )
    }

    @Test
    func testValueClassUpcastedToAnyUnboxed() throws {
        let source = """
        value class Meter(val amount: Int)

        fun toAny(m: Meter): Any = m
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Upcasting value class to Any should not produce errors; got: \(errors.map { $0.message })")
    }

    @Test
    func testNullableValueClassIsRecognizedAsValueType() throws {
        let source = """
        value class Token(val value: String)

        fun maybeToken(): Token? = null
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let tokenSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("Token")
        }))
        #expect(tokenSymbol.flags.contains(.valueType), "Token value class should retain valueType flag when used as nullable")
    }

    @Test
    func testValueClassMemberFunctionIsRegistered() throws {
        let source = """
        value class Meter(val amount: Int) {
            fun doubled(): Int = amount * 2
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let meterSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("Meter")
        }))
        #expect(meterSymbol.flags.contains(.valueType))

        let doubledExists = sema.symbols.allSymbols().contains(where: { symbol in
            symbol.kind == .function && symbol.name == interner.intern("doubled")
        })
        #expect(doubledExists, "Member function 'doubled' should be registered in the symbol table for value class Meter")
    }

    @Test
    func testValueClassImplementingInterfaceHasValueTypeFlag() throws {
        let source = """
        interface Measurable {
            fun measure(): Int
        }

        value class Meter(val amount: Int) : Measurable {
            override fun measure(): Int = amount
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let meterSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("Meter")
        }))
        #expect(meterSymbol.flags.contains(.valueType), "value class implementing interface should retain valueType flag")
    }

    @Test
    func testValueClassWithCompanionObjectDoesNotAffectValueFlag() throws {
        let source = """
        value class Score(val points: Int) {
            companion object {
                val ZERO = Score(0)
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let scoreSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("Score")
        }))
        #expect(scoreSymbol.flags.contains(.valueType), "value class with companion object should retain valueType flag")
    }

    @Test
    func testValueClassToStringFunctionParsesWithoutError() throws {
        let source = """
        value class Version(val code: Int) {
            override fun toString(): String = "Version(${'$'}code)"
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "value class with overridden toString should compile without errors; got: \(errors.map { $0.message })"
        )
    }

    @Test
    func testValueClassUsedInWhenExpressionCompiles() throws {
        let source = """
        value class HttpStatus(val code: Int)

        fun describe(s: HttpStatus): String {
            return when (s.code) {
                200 -> "OK"
                404 -> "Not Found"
                else -> "Other"
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "value class used in when-expression should compile without errors; got: \(errors.map { $0.message })"
        )
    }

    @Test
    func testMultipleValueClassesAreIndependentlyTracked() throws {
        let source = """
        value class MeterId(val raw: Int)
        value class ScoreId(val raw: Int)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let valueTypeSymbols = sema.symbols.allSymbols().filter {
            $0.kind == .class && $0.flags.contains(.valueType)
        }
        let names = valueTypeSymbols.map { interner.resolve($0.name) }
        #expect(names.contains("MeterId"), "MeterId should be registered as a value class")
        #expect(names.contains("ScoreId"), "ScoreId should be registered as a value class")
        #expect(valueTypeSymbols.count >= 2, "Both value classes should be independently tracked")

        for sym in valueTypeSymbols {
            let underlying = sema.symbols.valueClassUnderlyingType(for: sym.id)
            #expect(underlying != nil, "\(interner.resolve(sym.name)) should have an underlying type recorded")
        }
    }
}
#endif
