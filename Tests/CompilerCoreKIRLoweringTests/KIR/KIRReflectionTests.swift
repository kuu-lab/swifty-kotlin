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

    @Test func legacyPropertiesDoNotReplaceDeclaredExtensions() throws {
        let ctx = try kirContext(from: """
        package sample
        import kotlin.reflect.KClass
        class Model
        val KClass<*>.properties: String get() = "property"
        fun KClass<*>.properties(): String = "function"
        fun read(): String = Model::class.properties
        fun typedRead(klass: KClass<*>): String = klass.properties
        fun safeRead(klass: KClass<*>?): String? = klass?.properties
        fun literalCall(): String = Model::class.properties()
        fun typedCall(klass: KClass<*>): String = klass.properties()
        fun safeCall(klass: KClass<*>?): String? = klass?.properties()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let declarations = sema.symbols.lookupAll(fqName: ["sample", "properties"].map(ctx.interner.intern))
        let property = try #require(declarations.first { sema.symbols.symbol($0)?.kind == .property })
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let function = try #require(declarations.first { sema.symbols.symbol($0)?.kind == .function })
        for (name, selected) in [("read", getter), ("typedRead", getter), ("safeRead", getter), ("literalCall", function), ("typedCall", function), ("safeCall", function)] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            #expect(kirCalls(in: body).contains { $0.symbol == selected })
            #expect(!kirCalls(in: body).contains { ctx.interner.resolve($0.callee) == "__kk_kclass_properties" })
        }

    }

    @Test func importedPropertiesExtensionsUseSelectedDeclarations() throws {
        let ctx = makeContextFromSources([
            """
            package provider
            import kotlin.reflect.KClass
            val KClass<*>.properties: String get() = "property"
            fun KClass<*>.properties(): String = "function"
            """,
            """
            package consumer
            import kotlin.reflect.KClass
            import provider.properties
            class Model
            fun literalRead(): String = Model::class.properties
            fun typedRead(klass: KClass<*>): String = klass.properties
            fun safeRead(klass: KClass<*>?): String? = klass?.properties
            fun literalCall(): String = Model::class.properties()
            fun typedCall(klass: KClass<*>): String = klass.properties()
            fun safeCall(klass: KClass<*>?): String? = klass?.properties()
            """,
        ], includeStdlib: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let declarations = sema.symbols.lookupAll(fqName: ["provider", "properties"].map(ctx.interner.intern))
        let property = try #require(declarations.first { sema.symbols.symbol($0)?.kind == .property })
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let function = try #require(declarations.first { sema.symbols.symbol($0)?.kind == .function })
        for (name, selected) in [("literalRead", getter), ("typedRead", getter), ("safeRead", getter),
                                 ("literalCall", function), ("typedCall", function), ("safeCall", function)] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            #expect(kirCalls(in: body).contains { $0.symbol == selected })
        }
    }

    @Test(arguments: ["constructors", "sealedSubclasses", "objectInstance"]) func nativeReflectionPropertyDoesNotReplaceSameNamedFunctionInBootstrap(member: String) throws {
        let ctx = try kirContext(from: """
        package sample
        import kotlin.reflect.KClass
        class Box
        fun KClass<*>.\(member)(): String = "extension"
        fun property(): \(member == "objectInstance" ? "Box?" : (member == "constructors" ? "Collection<kotlin.reflect.KFunction<Box>>" : "List<KClass<out Box>>")) = Box::class.\(member)
        fun explicit(): String = Box::class.\(member)()
        fun typed(k: KClass<*>): String = k.\(member)()
        fun safe(k: KClass<*>?): String? = k?.\(member)()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(
            fqName: ["sample", member].map(ctx.interner.intern)
        ))
        let explicit = try ["explicit", "typed", "safe"].map { try findKIRFunctionBody(named: $0, in: try #require(ctx.kir), interner: ctx.interner) }
        #expect(explicit.allSatisfy { kirCalls(in: $0).contains { $0.symbol == extensionSymbol } })
    }

    @Test func instanceCheckUsesTheSelectedMemberRatherThanSameNamedExtensions() throws {
        let ctx = try kirContext(from: """
        package sample
        import kotlin.reflect.KClass

        fun KClass<*>.isInstance(marker: String, count: Int): String = "$marker:$count"
        fun selected(k: KClass<*>, value: Any?): Boolean = k.isInstance(value)
        fun literal(): String = Int::class.isInstance("literal", 1)
        fun variable(k: KClass<*>): String = k.isInstance("variable", 2)
        fun safe(k: KClass<*>?): String? = k?.isInstance("safe", 3)
        fun KClass<*>.implicit(): String = isInstance("implicit", 4)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(
            fqName: ["sample", "isInstance"].map(ctx.interner.intern)
        ))
        let builtin = ctx.interner.intern("__kk_kclass_isInstance")
        let selected = try findKIRFunctionBody(named: "selected", in: module, interner: ctx.interner)
        #expect(kirCalls(in: selected).contains { $0.callee == builtin && $0.arguments.count == 2 })
        for name in ["literal", "variable", "safe", "implicit"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(in: body)
            #expect(calls.contains { $0.symbol == extensionSymbol })
            #expect(!calls.contains { $0.callee == builtin })
        }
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
    }
}

@Suite
struct ContextCallableReflectionTests {
    @Test
    func nominalReflectionReceiverClassifierKeepsFamilyAndPackageBoundaries() throws {
        let cases: [(path: [String], callable: Bool, function: Bool)] = [
            (["kotlin", "reflect", "KCallable"], true, true),
            (["kotlin", "reflect", "KFunction"], true, true),
            (["kotlin", "reflect", "KFunction2"], true, true),
            (["kotlin", "reflect", "KSuspendFunction1"], true, true),
            (["kotlin", "reflect", "KProperty"], true, false),
            (["kotlin", "reflect", "KProperty0"], true, false),
            (["kotlin", "reflect", "KProperty1"], true, false),
            (["kotlin", "reflect", "KProperty2"], true, false),
            (["kotlin", "reflect", "KMutableProperty"], true, false),
            (["kotlin", "reflect", "KMutableProperty0"], true, false),
            (["kotlin", "reflect", "KMutableProperty1"], true, false),
            (["kotlin", "reflect", "KMutableProperty2"], true, false),
            (["kotlin", "reflect", "KProperty3"], false, false),
            (["kotlin", "reflect", "KFunctionX"], false, false),
            (["kotlin", "reflect", "KSuspendFunction"], false, false),
            (["local", "reflect", "KFunction"], false, false),
            (["kotlin", "other", "KProperty"], false, false),
            (["KCallable"], false, false),
        ]
        for entry in cases {
            let fixture = makeKIRDirectLoweringFixture()
            let owner = defineSemanticSymbol(in: fixture, kind: .interface, fqName: entry.path)
            let receiverType = fixture.types.make(.classType(ClassType(
                classSymbol: owner, args: [], nullability: .nullable
            )))
            let property = defineSemanticSymbol(
                in: fixture, kind: .property, fqName: entry.path + ["name"], flags: [.synthetic]
            )
            let receiver = fixture.kirArena.appendTemporary(type: receiverType)
            let result = fixture.kirArena.appendTemporary(type: fixture.types.stringType)
            var instructions: [KIRInstruction] = []
            let handled = fixture.driver.callLowerer.tryLowerKCallableNameAccess(
                propertySymbol: property, receiverType: receiverType,
                receiverID: receiver, result: result,
                calleeName: fixture.interner.intern("name"),
                sema: fixture.sema, interner: fixture.interner, instructions: &instructions
            )
            #expect(handled == entry.callable, "\(entry.path)")
            if entry.callable {
                let call = try #require(kirCalls(in: instructions).first)
                #expect(call.arguments == [receiver])
                #expect(call.result == result)
                #expect(!call.canThrow)
            } else {
                #expect(instructions.isEmpty)
            }

            let range = makeRange()
            let receiverExpr = appendTypedExpr(.nullLiteral(range), type: receiverType, fixture: fixture)
            let memberName = fixture.interner.intern("isSuspend")
            let member = appendTypedExpr(
                .memberCall(receiver: receiverExpr, callee: memberName, typeArgs: [], args: [], range: range),
                type: fixture.types.booleanType, fixture: fixture
            )
            var memberInstructions: [KIRInstruction] = []
            let memberResult = fixture.driver.callLowerer.tryLowerKFunctionMemberAccess(
                member, receiverExpr: receiverExpr, calleeName: memberName,
                ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena,
                interner: fixture.interner, propertyConstantInitializers: [:],
                instructions: &memberInstructions
            )
            #expect((memberResult != nil) == entry.function, "\(entry.path)")
            if entry.function {
                #expect(kirCalls(in: memberInstructions).last?.result == memberResult)
            } else {
                #expect(memberInstructions.isEmpty)
            }
        }
    }

    @Test func bootstrapCallableMetadataUsesTheCorrectGetter() throws {
        let ctx = try kirContext(from: """
        import kotlin.reflect.*
        fun susp(f: KFunction<*>) = f.isSuspend
        fun typ(f: KCallable<*>) = f.returnType
        fun nm(f: KCallable<*>) = f.name
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        for (function, getter) in [
            ("susp", "__kk_kfunction_is_suspend"),
            ("typ", "__kk_kcallable_get_return_type"),
            ("nm", "__kk_kcallable_get_name"),
        ] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let calls = kirCalls(in: body)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(ctx.interner.resolve(call.callee) == getter)
            #expect(call.arguments.count == 1)
        }
    }

    /// Recover the invocation function from the real reflection registration
    /// pointer slot, not the generated function name.
    private func reflectionForwardedArguments(
        to target: SymbolID, in module: KIRModule, context: CompilationContext
    ) throws -> [[KIRExprID]] {
        let sema = try #require(context.sema)
        let functions = findAllKIRFunctions(in: module)
        let registration = context.interner.intern("__kk_kcallable_register")
        let invokers = Set(functions.flatMap(\.body).compactMap { instruction -> SymbolID? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == registration, arguments.count == 9,
                  case let .symbolRef(symbol)? = module.arena.expr(arguments[1])
            else { return nil }
            return symbol
        })
        var forwarded: [[KIRExprID]] = []
        for function in functions where invokers.contains(function.symbol) {
            for case let .call(symbol, _, arguments, _, _, _, _, _) in function.body where symbol == target {
                #expect(function.params.map(\.type) == Array(repeating: sema.types.intType, count: 3))
                forwarded.append(arguments)
            }
        }
        try #require(!forwarded.isEmpty)
        return forwarded
    }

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
        let arguments = try reflectionForwardedArguments(to: target.symbol, in: module, context: ctx)
        #expect(target.params.count == 1)
        #expect(arguments.allSatisfy { $0.count == target.params.count })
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
        let arguments = try reflectionForwardedArguments(to: target.symbol, in: module, context: ctx)
        #expect(target.params.count == 3)
        #expect(arguments.allSatisfy { $0.compactMap { module.arena.exprType($0) } == target.params.map(\.type) })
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
        let arguments = try reflectionForwardedArguments(to: target.symbol, in: module, context: ctx)
        #expect(target.params.count == 3)
        #expect(arguments.allSatisfy { $0.compactMap { module.arena.exprType($0) } == target.params.map(\.type) })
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
        let arguments = try reflectionForwardedArguments(to: getter.symbol, in: module, context: ctx)
        #expect(arguments.allSatisfy { $0.count == getter.params.count })
    }
}
