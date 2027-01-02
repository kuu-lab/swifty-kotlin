@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing

@Suite("JVM static member")
struct JVMStaticMemberResolutionTests {

    @Test("Production frontend applies Lean policies to owner bridges")
    func productionFrontendUsesLeanPolicies() throws {
        let path = "/virtual/JvmStaticMembers.kt"
        let source = """
        interface InterfaceHolder {
            companion object {
                @JvmStatic fun interfaceAnswer(): Int = 7
            }
        }

        class Holder {
            companion object {
                @JvmStatic fun first(): Unit {}
                @JvmStatic suspend fun second(x: Int): Int = x
                @JvmStatic @JvmSynthetic fun hidden(): Unit {}
                fun notStatic(): Int = 0
            }
        }
        """
        let options = CompilerOptions(
            moduleName: "JvmStaticMembers",
            inputs: [path],
            outputPath: "/virtual/JvmStaticMembers.jar",
            emit: .jvmJar,
            target: .hostDefault()
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)

        let holder = try #require(program.classes.first { $0.name == "Holder" })
        let bridges = holder.functions.filter { ["first", "second", "hidden"].contains($0.reference.name) }
        #expect(bridges.map(\.reference.name) == ["first", "second", "hidden"])
        #expect(bridges.map(\.access) == [0x0019, 0x0019, 0x1019])
        #expect(bridges.map(\.isSuspend) == [false, true, false])
        #expect(bridges.map { $0.reference.result == .unit } == [true, false, true])
        #expect(bridges.map(\.isJvmSynthetic) == [false, false, true])
        #expect(bridges.allSatisfy {
            !$0.isSynthetic && $0.isMetadataHidden && !$0.checksParameters
        })

        let interfaceHolder = try #require(program.classes.first { $0.name == "InterfaceHolder" })
        let interfaceBridge = try #require(interfaceHolder.functions.first { $0.reference.name == "interfaceAnswer" })
        #expect(interfaceBridge.access == 0x0009)
        #expect(interfaceBridge.isMetadataHidden)
    }
}

#if canImport(Testing)
@testable import CompilerTestSupport
import TestStdlibCache

extension CompanionObjectTests {

    @Test(arguments: ["", "Factory"])
    func testCompanionMembersResolveInsideOwner(companionName: String) throws {
        let qualifier = companionName.isEmpty ? "Companion" : companionName
        let source = """
        class Log {
            val size: Int = 0
            fun add(value: String): Boolean = true
        }
        class C {
            val initialSize: Int = log.size
            init { log.add("init") }
            fun prop(): Int = log.size
            fun add() { log.add("x") }
            fun call(): C = create()
            fun inc() {
                count++; ++count
                C.count++; ++C.count
                \(qualifier).count++; ++\(qualifier).count
            }
            fun qualified() { C.log.add("c"); \(qualifier).log.add("companion") }
            companion object \(companionName) {
                val log = Log()
                var count = 0
                fun create() = C()
            }
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func testFactoryConstAndLoweringSema() throws {
        let sources: [String] = [
            // testCompanionFactoryFunctionResolvesEndToEnd
            """
            package sample0
                    class Foo(val x: Int) {
                        companion object {
                            fun create(): Foo = Foo(0)
                        }
                    }
                    fun main() {
                        val f: Foo = Foo.create()
                    }

            """,

            // testCompanionConstValAccessResolvesEndToEnd
            """
            package sample1
                    class Foo {
                        companion object {
                            const val MAX_COUNT: Int = 100
                        }
                    }
                    fun main() {
                        val m: Int = Foo.MAX_COUNT
                    }

            """,

            // testCompanionFactoryAndConstValCombinedEndToEnd
            """
            package sample2
                    class Foo(val x: Int) {
                        companion object {
                            const val MAX_COUNT: Int = 100
                            fun create(): Foo = Foo(0)
                        }
                    }
                    fun main() {
                        val f: Foo = Foo.create()
                        val m: Int = Foo.MAX_COUNT
                    }

            """,

            // testNamedCompanionFactoryResolvesEndToEnd
            """
            package sample3
                    class Widget {
                        companion object Factory {
                            fun create(): Widget = Widget()
                        }
                    }
                    fun main() {
                        val w: Widget = Widget.create()
                    }

            """
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            // testCompanionFactoryFunctionResolvesEndToEnd

            do {
                let sample0Path = paths[0]
                let sampleDiags = diagnosticsForPath(sample0Path, in: ctx)

                        #expect(
                            !sampleDiags.hasError,
                            "Expected no sema errors for Foo.create(), got: \(sampleDiags.map(\.code))"
                        )

            }
            // testCompanionConstValAccessResolvesEndToEnd

            do {
                let sample1Path = paths[1]
                let sampleDiags = diagnosticsForPath(sample1Path, in: ctx)

                        #expect(
                            !sampleDiags.hasError,
                            "Expected no sema errors for Foo.MAX_COUNT, got: \(sampleDiags.map(\.code))"
                        )

            }
            // testCompanionFactoryAndConstValCombinedEndToEnd

            do {
                let sample2Path = paths[2]
                let sampleDiags = diagnosticsForPath(sample2Path, in: ctx)

                        #expect(
                            !sampleDiags.hasError,
                            "Expected no sema errors, got: \(sampleDiags.map(\.code))"
                        )

            }
            // testNamedCompanionFactoryResolvesEndToEnd

            do {
                let sample3Path = paths[3]
                let sampleDiags = diagnosticsForPath(sample3Path, in: ctx)

                        #expect(
                            !sampleDiags.hasError,
                            "Expected no errors for named companion factory, got: \(sampleDiags.map(\.code))"
                        )

            }

        }
    }

    @Test func testCompanionFactoryAndConstValKIRLowering() throws {
        let source = """
        package test
        class Foo(val x: Int) {
            companion object {
                const val MAX_COUNT: Int = 100
                fun create(): Foo = Foo(0)
            }
        }
        fun main() {
            val f: Foo = Foo.create()
            val m: Int = Foo.MAX_COUNT
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected no KIR errors, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )

        let module = try #require(ctx.kir)
        let functionNames = findAllKIRFunctions(in: module).map { function in
            ctx.interner.resolve(function.name)
        }

        #expect(
            functionNames.contains(where: { $0.hasPrefix("__companion_init_") }),
            "Expected synthesized companion initializer, got: \(functionNames)"
        )

        #expect(
            functionNames.contains("create"),
            "Expected companion function 'create' in KIR, got: \(functionNames)"
        )
    }

    @Test func testCompanionSingletonInitSynthesizedExactlyOnce() throws {
        let source = """
        class Host {
            companion object {
                val counter: Int = 1
                fun get(): Int = counter
            }
        }
        fun main() {
            val v: Int = Host.get()
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected no errors, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )

        let module = try #require(ctx.kir)
        let expectedInitName = try companionInitializerName(forOwnerNamed: "Host", in: ctx)
        let companionInits = findAllKIRFunctions(in: module).compactMap { function -> String? in
            let name = ctx.interner.resolve(function.name)
            return name == expectedInitName ? name : nil
        }
        #expect(
            companionInits.count == 1,
            "Expected exactly one Host companion initializer, got \(companionInits.count): \(companionInits)"
        )
    }

    @Test func testCompanionObjectFullPipelineLowering() throws {
        let source = """
        class Foo(val x: Int) {
            companion object {
                const val DEFAULT: Int = 42
                fun of(v: Int): Foo = Foo(v)
            }
        }
        fun main() {
            val d: Int = Foo.DEFAULT
            val f: Foo = Foo.of(1)
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected no errors after full lowering, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }

    @Test func testCompanionPropertyInitializerInKIRBody() throws {
        let source = """
        class Config {
            companion object {
                val defaultTimeout: Int = 30
            }
        }
        fun main(): Int = Config.defaultTimeout
        """

        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected no KIR errors, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )

        let module = try #require(ctx.kir)
        // BUG-274: property initializers now live in the *lazy* companion
        // init function (guarded by a `$initialized` flag, run on first
        // access) rather than the eager one (which only allocates the
        // dispatch object and registers type edges/vtable slots).
        let expectedInitName = try companionLazyInitializerName(forOwnerNamed: "Config", in: ctx)
        let companionInitFn = findAllKIRFunctions(in: module).compactMap { function -> KIRFunction? in
            let name = ctx.interner.resolve(function.name)
            return name == expectedInitName ? function : nil
        }.first
        let initBody = try #require(companionInitFn, "Expected companion lazy init function").body
        // Property initializers write the backing field directly via
        // `storeGlobal`; the former `.copy` into a backing-field symbol
        // was rewritten as a receiver-less setter call. Filter out the
        // `$initialized` flag store so the assertion pins the property
        // store itself.
        let sema = try #require(ctx.sema)
        let ownerSymbol = try #require(ctx.symbol("Config"))
        let companionSymbol = try #require(sema.symbols.companionObjectSymbol(for: ownerSymbol))
        let flagFQName = (sema.symbols.symbol(companionSymbol)?.fqName ?? [])
            + [ctx.interner.intern("$initialized")]
        let flagSymbol = sema.symbols.lookup(fqName: flagFQName)
        let hasBackingFieldStore = initBody.contains { instruction in
            guard case let .storeGlobal(_, symbol) = instruction else { return false }
            return symbol != flagSymbol
        }
        #expect(hasBackingFieldStore, "Expected storeGlobal in companion lazy init body for property initialization")
    }

    /// A `const val` read is inlined at the use site, so — unlike a
    /// non-const member access — it must not call the owner's lazy
    /// initializer (kotlinc never runs clinit for it).
    ///
    /// See `Tests/SharedFixtures/Kotlin/object_const_val_no_lazy_init.kt`.
    @Test func testConstValReadDoesNotTriggerLazyInit() throws {
        func mainLazyInitCalls(_ source: String) throws -> [String] {
            let ctx = try kirContext(from: source, includeStdlib: true)
            #expect(
                !ctx.diagnostics.hasError,
                "Expected no KIR errors, got: \(ctx.diagnostics.diagnostics.map(\.code))"
            )
            let module = try #require(ctx.kir)
            let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
            return extractCallees(from: mainBody, interner: ctx.interner).filter { $0.contains("_lazy_init_") }
        }

        let constOnly = try mainLazyInitCalls("""
        object O { const val C = 1; init { println("O init") } }
        class K { companion object { const val X = 5; init { println("K init") } } }
        fun main() { println(O.C); println(K.X) }
        """)
        #expect(constOnly.isEmpty, "const val reads must not trigger lazy init, got: \(constOnly)")

        let nonConst = try mainLazyInitCalls("""
        object O { const val C = 1; val d = 2; init { println("O init") } }
        class K { companion object { const val X = 5; val y = 6; init { println("K init") } } }
        fun main() { println(O.C); println(O.d); println(K.X); println(K.y) }
        """)
        #expect(nonConst.contains { $0.hasPrefix("__object_lazy_init_") }, "got: \(nonConst)")
        #expect(nonConst.contains { $0.hasPrefix("__companion_lazy_init_") }, "got: \(nonConst)")
    }

    private func companionInitializerName(
        forOwnerNamed ownerName: String,
        in ctx: CompilationContext
    ) throws -> String {
        let sema = try #require(ctx.sema)
        let ownerSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(ownerName)]))
        let companionSymbol = try #require(sema.symbols.companionObjectSymbol(for: ownerSymbol))
        return "__companion_init_\(ownerSymbol.rawValue)_\(companionSymbol.rawValue)"
    }

    /// BUG-274: name of the lazy companion initializer synthesized by
    /// `synthesizeCompanionLazyInit` -- guarded by a `$initialized` flag and
    /// run on first access, rather than unconditionally at module start.
    private func companionLazyInitializerName(
        forOwnerNamed ownerName: String,
        in ctx: CompilationContext
    ) throws -> String {
        let sema = try #require(ctx.sema)
        let ownerSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(ownerName)]))
        let companionSymbol = try #require(sema.symbols.companionObjectSymbol(for: ownerSymbol))
        return "__companion_lazy_init_\(companionSymbol.rawValue)"
    }

}

@Suite
struct DelegatedObjectMemberPropertyReferenceTests {
    /// KUU-3803: a bound `O::member` reference on a singleton `object`
    /// delegated `var` crashed with SIGSEGV — the generated KProperty
    /// wrapper invoked the real delegated accessor one argument short.
    /// KSP-505 keeps the reference receiver-free because *stored* object
    /// properties read a global slot, but a delegated accessor keeps its
    /// dispatch-receiver (`t`) parameter for the `getValue`/`setValue`
    /// forward, so the wrapper must load the singleton and pass it.
    @Test
    func objectDelegatedReferencePassesSingletonReceiverToAccessors() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try loweringContext(from: """
            object Delegate {
                operator fun getValue(t: Any?, p: kotlin.reflect.KProperty<*>): String = ""
                operator fun setValue(t: Any?, p: kotlin.reflect.KProperty<*>, v: String) {}
            }
            object O { var member: String by Delegate }
            fun main() { O::member.set("") }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        _ = try #require(ctx.sema)
        let objectSymbol = try #require(ctx.symbol("O"))
        let propertySymbol = try #require(ctx.symbol("O.member"))
        let getterAccessor = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
        let setterAccessor = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: propertySymbol)

        /// The symbol a call argument's `constValue` materializes, when it is
        /// a `symbolRef` literal (the singleton handle for the owner arg).
        func symbolMaterialized(by expr: KIRExprID, in body: [KIRInstruction]) -> SymbolID? {
            for instruction in body {
                if case let .constValue(result, .symbolRef(symbol)) = instruction, result == expr {
                    // The same symbolRef must be present in the arena and the emitted value.
                    let arenaSymbol: SymbolID?
                    if case let .symbolRef(value) = module.arena.expr(expr) {
                        arenaSymbol = value
                    } else {
                        arenaSymbol = nil
                    }
                    #expect(arenaSymbol == symbol)
                    return symbol
                }
            }
            return nil
        }

        let functions = findAllKIRFunctions(in: module)

        let setterCalls = functions.flatMap { function in
            kirCalls(to: setterAccessor, in: function.body).map { ($0, function.body) }
        }
        let singletonSetterCall = setterCalls.first { call, body in
            call.arguments.count == 2
                && call.arguments.first.flatMap { symbolMaterialized(by: $0, in: body) } == objectSymbol
        }
        #expect(
            singletonSetterCall != nil,
            "the wrapper `set` must call the delegated setter as (singleton, value)"
        )
        #expect(
            setterCalls.allSatisfy { call, _ in call.arguments.count == 2 },
            "a delegated setter always wants (receiver, value) — no arity-short call site may remain"
        )

        let getterCalls = functions.flatMap { function in
            kirCalls(to: getterAccessor, in: function.body).map { ($0, function.body) }
        }
        let singletonGetterCall = getterCalls.first { call, body in
            call.arguments.count == 1
                && call.arguments.first.flatMap { symbolMaterialized(by: $0, in: body) } == objectSymbol
        }
        #expect(
            singletonGetterCall != nil,
            "the wrapper `get` must call the delegated getter as (singleton)"
        )
    }
}
#endif
