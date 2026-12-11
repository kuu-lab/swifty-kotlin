@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport
import RuntimeABI

@Suite
struct KClassBooleanIntrospectionTests {

    private func callsForMain(_ source: String) throws -> (CompilationContext, [KIRCallSite]) {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        #expect(
            !(ctx.diagnostics.hasError),
            "Expected source to type-check, got: \(ctx.diagnostics.diagnostics)"
        )
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        return (ctx, kirCalls(in: body))
    }

    private func runtimeCall(named callee: String, in ctx: CompilationContext, calls: [KIRCallSite]) -> KIRCallSite? {
        let interned = ctx.interner.intern(callee)
        return calls.first { $0.callee == interned }
    }

    @Test func testClassLiteralIsDataEmitsRuntimeCallAndMetadata() throws {
        let (ctx, calls) = try callsForMain("""
        data class Point(val x: Int)
        fun main() {
            println(Point::class.isData)
        }
        """)
        let flagCall = try #require(
            runtimeCall(named: "__kk_kclass_is_data", in: ctx, calls: calls),
            "Point::class.isData should emit __kk_kclass_is_data, got: \(calls)"
        )
        let creation = try #require(calls.first { $0.callee == KIRRuntimeFunction.kClassCreate.name(in: ctx.interner) })
        let classValue = try #require(creation.result)
        let typeToken = try #require(creation.arguments.first)
        let metadata = try #require(calls.first { $0.callee == KIRRuntimeFunction.kClassMetadata.name(in: ctx.interner) })
        #expect(metadata.arguments.first == typeToken)
        #expect(flagCall.arguments.first == classValue)
        #expect(metadata.index < flagCall.index)
    }

    @Test func testClassLiteralIsSealedEmitsRuntimeCall() throws {
        let (ctx, calls) = try callsForMain("""
        sealed class Shape
        fun main() {
            println(Shape::class.isSealed)
        }
        """)
        #expect(
            runtimeCall(named: "__kk_kclass_is_sealed", in: ctx, calls: calls) != nil,
            "Shape::class.isSealed should emit __kk_kclass_is_sealed, got: \(calls)"
        )
    }

    @Test func testClassLiteralIsValueEmitsRuntimeCall() throws {
        let (ctx, calls) = try callsForMain("""
        @JvmInline
        value class Wrapped(val v: Int)
        fun main() {
            println(Wrapped::class.isValue)
        }
        """)
        #expect(
            runtimeCall(named: "__kk_kclass_is_value", in: ctx, calls: calls) != nil,
            "Wrapped::class.isValue should emit __kk_kclass_is_value, got: \(calls)"
        )
    }

    @Test func testClassLiteralTypeKindMembersEmitRuntimeCalls() throws {
        let extensionCases: [(decl: String, reference: String, member: String)] = [
            ("enum class Color { RED }", "Color", "isEnum"),
            ("interface Iface", "Iface", "isInterface"),
            ("object Singleton", "Singleton", "isObject"),
        ]
        for testCase in extensionCases {
            let (ctx, calls) = try callsForMain("""
            \(testCase.decl)
            fun main() {
                println(\(testCase.reference)::class.\(testCase.member))
            }
            """)
            let getter = try kClassExtensionGetter(named: testCase.member, in: ctx)
            #expect(
                calls.contains { $0.symbol == getter },
                "\(testCase.reference)::class.\(testCase.member) should resolve to the Kotlin \(testCase.member) getter, got: \(calls)"
            )
        }

        let (ctx, calls) = try callsForMain("""
        fun interface F { fun run() }
        fun main() {
            println(F::class.isFun)
        }
        """)
        #expect(
            runtimeCall(named: "__kk_kclass_is_fun", in: ctx, calls: calls) != nil,
            "F::class.isFun should emit __kk_kclass_is_fun, got: \(calls)"
        )
    }

    @Test func testVariableReceiverIsDataEmitsRuntimeCall() throws {
        let (ctx, calls) = try callsForMain("""
        import kotlin.reflect.KClass
        data class Point(val x: Int)
        fun main() {
            val k: KClass<Point> = Point::class
            println(k.isData)
        }
        """)
        #expect(
            runtimeCall(named: "__kk_kclass_is_data", in: ctx, calls: calls) != nil,
            Comment(rawValue: "k.isData on a KClass<Point> variable should emit __kk_kclass_is_data "
                + "(not fall through to an undefined _isData symbol), got: \(calls)")
        )
    }

    @Test func testVariableReceiverStandaloneClassRefRegistersMetadata() throws {
        let (ctx, calls) = try callsForMain("""
        import kotlin.reflect.KClass
        data class Point(val x: Int)
        fun main() {
            val k: KClass<Point> = Point::class
            println(k.isData)
        }
        """)
        #expect(
            calls.contains { $0.callee == KIRRuntimeFunction.kClassMetadata.name(in: ctx.interner) },
            "Standalone Point::class should register metadata, got: \(calls)"
        )
    }
}

@Suite
struct SingletonKClassMetadataTests {
    @Test
    func eagerSingletonInitializersRegisterTheirOwnClassifierMetadata() throws {
        let source = """
        package singletonmetadata
        object Token
        private object Hidden
        interface Marker
        class Holder {
            object Nested : Marker
            companion object Named
        }
        """
        let path = "/virtual/singleton-metadata.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for name in ["Token", "Hidden", "Holder.Nested", "Holder.Named"] {
            let fqName = "singletonmetadata." + name
            let symbol = try #require(sema.symbols.lookup(fqName: fqName.split(separator: ".").map {
                ctx.interner.intern(String($0))
            }))
            let initializer = try #require(findAllKIRFunctions(in: module).first {
                let initializerName = ctx.interner.resolve($0.name)
                return initializerName == "__object_init_\(symbol.rawValue)"
                    || (initializerName.hasPrefix("__companion_init_")
                        && initializerName.hasSuffix("_\(symbol.rawValue)"))
            })
            let calls = kirCalls(in: initializer.body)
            let typeID = RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: symbol, sema: sema, interner: ctx.interner
            )
            let token = RuntimeTypeCheckToken.encode(
                base: RuntimeTypeCheckToken.nominalBase, nullable: false, payload: typeID
            )
            let metadata = try #require(calls.first {
                ctx.interner.resolve($0.callee) == "__kk_kclass_register_metadata"
                    && $0.arguments.first.map { module.arena.expr($0) == .intLiteral(token) } == true
            }, "Missing eager metadata for \(fqName)")
            let abi = try #require(RuntimeABISpec.allFunctions.first {
                $0.name == ctx.interner.resolve(metadata.callee)
            })
            #expect(metadata.arguments.count == abi.parameters.count)
            #expect(abi.parameters.allSatisfy { $0.type == .intptr })
            #expect(!metadata.canThrow)
            #expect(metadata.thrownResult == nil)
            #expect(module.arena.expr(metadata.arguments[1]) == .stringLiteral(ctx.interner.intern(fqName)))
            #expect(module.arena.expr(metadata.arguments[2]) == .stringLiteral(ctx.interner.intern(String(name.split(separator: ".").last!))))
        }
    }
}

struct ReifiedKClassCaptureTests {
    @Test
    func classLiteralUsesCapturedReifiedTokenInsideLambda() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let typeParameter = defineSemanticSymbol(
            in: fixture,
            kind: .typeParameter,
            fqName: ["pkg", "inlineName", "T"],
            flags: [.reifiedTypeParameter]
        )
        let tokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParameter)
        let tokenPair = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let capturedToken = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        fixture.driver.ctx.setLocalValue(capturedToken, for: tokenSymbol)

        let classType = fixture.types.make(.typeParam(TypeParamType(symbol: typeParameter)))
        let expression = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("T"), makeRange()))
        var instructions = [
            KIRInstruction.call(
                callee: fixture.interner.intern("__kk_pair_first"),
                arguments: [tokenPair],
                result: capturedToken,
                canThrow: false
            ),
        ]

        _ = fixture.driver.callLowerer.lowerKClassReflectMemberCall(
            expression,
            classRefTargetType: classType,
            memberName: "simpleName",
            args: [],
            ast: fixture.ast,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            propertyConstantInitializers: [:],
            instructions: &instructions
        )

        let createCall = try #require(instructions.first { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return fixture.interner.resolve(callee) == "__kk_kclass_create"
        })
        guard case let .call(_, _, arguments, _, _, _, _, _) = createCall else {
            Issue.record("Expected __kk_kclass_create call")
            return
        }
        #expect(arguments.first == capturedToken)
    }

    @Test
    func standaloneClassLiteralUsesTokenRestoredFromLambdaCapture() throws {
        let ctx = try kirContext(from: """
        private class OK2
        private inline fun invoke(block: () -> String): String = block()
        private inline fun <reified T : Any> name(): String =
            invoke { T::class.simpleName!! }
        fun main() { println(name<OK2>()) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        // KUU-4018: reified `T::class` lowers to `__kk_kclass_create_array` —
        // the captured component descriptor feeds
        // `__kk_array_component_element`, which yields 0 for non-array T and
        // the element descriptor when T resolves to `Array<E>`.
        let lambda = try #require(findAllKIRFunctions(in: module).first { function in
            let calls = kirCalls(in: function.body)
            return calls.contains { ctx.interner.resolve($0.callee) == "__kk_pair_first" }
                && calls.contains { $0.callee == KIRRuntimeFunction.kClassCreateArray.name(in: ctx.interner) }
        })
        let calls = kirCalls(in: lambda.body)
        let restore = try #require(calls.first { ctx.interner.resolve($0.callee) == "__kk_pair_first" })
        let create = try #require(calls.first { $0.callee == KIRRuntimeFunction.kClassCreateArray.name(in: ctx.interner) })
        let capturedToken = try #require(restore.result)
        #expect(create.arguments.first == capturedToken)
        #expect(calls.contains {
            $0.callee == KIRRuntimeFunction.arrayComponentElement.name(in: ctx.interner)
        })
    }
}

@Suite
struct ContextCallableReflectionTests {
    @Test
    func reflectionInvokerForwardsContextArgument() throws {
        let ctx = try kirContext(from: """
        context(c: String) fun ctxLen(): Int = c.length
        fun <T> withCtx(v: String, f: context(String) () -> T): T = with(v) { f() }
        fun main() { println(withCtx("hi", ::ctxLen)) }
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let target = try findKIRFunction(named: "ctxLen", in: module, interner: ctx.interner)
        let invoker = try #require(findAllKIRFunctions(in: module).first { function in
            ctx.interner.resolve(function.name).hasPrefix("kk_reflect_invoke_")
                && function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == target.symbol
                }
        })
        let arguments = try #require(invoker.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == target.symbol else { return nil }
            return arguments
        }.first)
        #expect(target.params.count == 1)
        #expect(arguments.count == target.params.count)
        #expect(extractCallees(from: invoker.body, interner: ctx.interner).contains("__kk_list_get"))
    }

    @Test
    func unboundReceiverPrecedesContextAndValueArguments() throws {
        let ctx = try kirContext(from: """
        context(c: String) fun Int.plusContext(delta: Int): Int = this + delta + c.length
        fun apply(f: context(String) (Int, Int) -> Int): Int = with("hi") { f(3, 4) }
        fun main() { println(apply(Int::plusContext)) }
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let target = try findKIRFunction(named: "plusContext", in: module, interner: ctx.interner)
        let invoker = try #require(findAllKIRFunctions(in: module).first { function in
            ctx.interner.resolve(function.name).hasPrefix("kk_reflect_invoke_")
                && function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == target.symbol
                }
        })
        let arguments = try #require(invoker.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == target.symbol else { return nil }
            return arguments
        }.first)
        #expect(target.params.count == 3)
        #expect(arguments.compactMap { module.arena.exprType($0) } == target.params.map(\.type))
    }

    @Test
    func reflectionInvokerForwardsMultipleContextsAndValueArgument() throws {
        let ctx = try kirContext(from: """
        context(c: String, offset: Int) fun combine(value: Int): Int = c.length + offset + value
        fun apply(f: context(String, Int) (Int) -> Int): Int = f("hi", 3, 4)
        fun main() { println(apply(::combine)) }
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let target = try findKIRFunction(named: "combine", in: module, interner: ctx.interner)
        let invoker = try #require(findAllKIRFunctions(in: module).first { function in
            ctx.interner.resolve(function.name).hasPrefix("kk_reflect_invoke_")
                && function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == target.symbol
                }
        })
        let arguments = try #require(invoker.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == target.symbol else { return nil }
            return arguments
        }.first)
        #expect(target.params.count == 3)
        #expect(arguments.compactMap { module.arena.exprType($0) } == target.params.map(\.type))
    }

    @Test
    func memberPropertyInvokerForwardsContextArguments() throws {
        let ctx = try kirContext(from: """
        class Box<E>(val x: E)
        class A<X, Y : Number> {
            context(box: Box<X>, y: Y)
            val p1: String get() = box.x.toString() + y.toString()
        }
        fun main() {
            with(Box("O")) {
                with(33) {
                    println(A<String, Int>().p1)
                }
            }
        }
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let getter = try #require(findAllKIRFunctions(in: module).first {
            $0.name == KnownCompilerNames(interner: ctx.interner).get
                && $0.params.count == 3
        })
        let invoker = try #require(findAllKIRFunctions(in: module).first { function in
            ctx.interner.resolve(function.name).hasPrefix("kk_reflect_invoke_")
                && function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == getter.symbol
                }
        })
        let arguments = try #require(invoker.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == getter.symbol else { return nil }
            return arguments
        }.first)
        #expect(arguments.count == getter.params.count)
    }
}
