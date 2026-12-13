@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct UseSiteVarianceFlowTests {

    @Test
    func testUseSiteVarianceBlocksWriteAndPreservesReadType() throws {
        let sources = [
            """
            package sample0

            class E

            class Box<T> {
                fun get(): T = throw E()
                fun set(v: T) {}
            }

            fun readOnly(box: Box<out Any>): Any = box.get()

            fun writeBlocked(box: Box<out Any>) {
                box.set(42)
            }
            """,
            """
            package sample1

            class E

            class Box<T> {
                fun get(): T = throw E()
                fun set(v: T) {}
            }

            fun starRead(box: Box<*>): Any? = box.get()

            fun starWrite(box: Box<*>) {
                box.set(42)
            }
            """,
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-VAR-OUT", atLeast: true)], includeStdlib: true)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)

        let outPath = ctx.inputPath()
        let outGetCall = try #require(firstExprID(in: ast, path: outPath, ctx: ctx) { exprID, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return callee == KnownCompilerNames(interner: ctx.interner).get
        })
        #expect(sema.bindings.exprType(for: outGetCall) == sema.types.anyType)

        let starPath = ctx.inputPath(1)
        let starGetCall = try #require(firstExprID(in: ast, path: starPath, ctx: ctx) { exprID, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return callee == KnownCompilerNames(interner: ctx.interner).get
        })
        #expect(sema.bindings.exprType(for: starGetCall) == sema.types.nullableAnyType)

        assertHasDiagnostic("KSWIFTK-SEMA-VAR-OUT", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    @Test
    func testProjectedReceiverAcceptsUnsafeVarianceMemberParameters() throws {
        let source = """
        open class A<out K> {
            fun foo(value: @UnsafeVariance K): K = value
            fun fooNullable(value: @UnsafeVariance K?): K? = value
        }

        class Derived<out K> : A<K>()

        class Multi<out K, out V> {
            fun fooBoth(key: @UnsafeVariance K, value: @UnsafeVariance V): K = key
        }

        fun test(a: A<*>): Any? = a.foo("OK")
        fun inherited(a: Derived<*>): Any? = a.foo("OK")
        fun nullable(a: A<*>): Any? = a.fooNullable(null)
        fun multiple(a: Multi<*, *>): Any? = a.fooBoth("K", "V")
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        assertNoDiagnostic("KSWIFTK-SEMA-VAR-OUT", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-VARIANCE", in: ctx)
    }

    @Test
    func testUseSiteInProjectionOnInDeclaredParameterIsAccepted() throws {
        // KUU-1381: a use-site `in` on an `in`-declared parameter is a redundant
        // projection — kotlinc accepts it and `Sink<in X>` behaves like `Sink<X>`.
        let source = """
        interface Sink<in T> { fun put(t: T) }
        class IS<T> : Sink<T> { override fun put(t: T) {} }

        val s1: Sink<in Int> = IS<Int>()
        val s2: Sink<in Int> = IS<Any>()
        val f: Sink<*> = IS<Int>()

        fun feed(s: Sink<in Int>) { s.put(9) }
        val call = feed(IS<Any>())
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let hasError = ctx.diagnostics.hasError
            #expect(!hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
        }
    }

    @Test
    func testUseSiteInProjectionOnInDeclaredParameterKeepsContravariantDirection() throws {
        // `Sink<in Any>` still rejects `Sink<Int>` — the projection is redundant,
        // not direction-flipping (kotlinc rejects the same shape).
        let source = """
        interface Sink<in T> { fun put(t: T) }
        class IS<T> : Sink<T> { override fun put(t: T) {} }

        val bad: Sink<in Any> = IS<Int>()
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)
        // The projection check runs outside the initializer subtype
        // path, so it keeps the generic constraint code.
        assertHasDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    @Test(arguments: [false, true])
    func forLoopOverMutableMapYieldsInvariantMutableEntry(useArtifact: Bool) throws {
        // KUU-1420: `for (e in mutableMap)` types the loop variable as
        // MutableMap.MutableEntry<K, V> — invariant args, mirroring the real
        // `MutableMap.iterator().next()` return type. The earlier `out`
        // projections on the element args marked `V` write-forbidden, so
        // `e.setValue(...)` was wrongly rejected with KSWIFTK-SEMA-VAR-OUT.
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
        fun rewrite(map: MutableMap<String, Int>) {
            for (e in map) {
                e.setValue(9)
            }
        }
        """
        let ctx = try semaContext(from: source, emit: useArtifact ? .executable : .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" })")
        assertNoDiagnostic("KSWIFTK-SEMA-VAR-OUT", in: ctx)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let setValueCall = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { exprID, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return callee == interner.intern("setValue")
        })
        let binding = try #require(sema.bindings.callBinding(for: setValueCall))
        let calleeSymbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(calleeSymbol.fqName == [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("MutableMap"),
            interner.intern("MutableEntry"),
            interner.intern("setValue"),
        ])
    }

    @Test(arguments: [false, true])
    func forLoopOverMutableMapEntriesAllowsSetValue(useArtifact: Bool) throws {
        // KUU-3456: the entries view must preserve invariant MutableEntry arguments.
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
        fun main() {
            val m = mutableMapOf(1 to "a")
            for (e in m.entries) {
                e.setValue("b")
            }
        }
        """
        let ctx = try semaContext(from: source, emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" })")
        assertNoDiagnostic("KSWIFTK-SEMA-VAR-OUT", in: ctx)

        let ast = try #require(ctx.ast)
        let interner = ctx.interner
        let setValueCall = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return callee == interner.intern("setValue")
        })
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callBinding(for: setValueCall))
        let calleeSymbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(calleeSymbol.fqName == [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("MutableMap"),
            interner.intern("MutableEntry"),
            interner.intern("setValue"),
        ])
    }

    @Test
    func testIndexedAccessAndAssignApplyProjectedReceiverVariance() throws {
        // Indexed operators must honor the receiver's use-site projection the
        // same way member calls do: `out` forbids `set`, `in` reads the
        // captured upper bound instead of the raw type argument (kotlinc
        // parity — `xs[0]` used to bind E directly and accept both shapes).
        let sources = [
            """
            package indexedOut

            class E

            class Box<T> {
                operator fun get(index: Int): T = throw E()
                operator fun set(index: Int, v: T) {}
            }

            fun readOk(box: Box<out Any>): Any = box[0]

            fun writeBlocked(box: Box<out Any>) {
                box[0] = 42
            }

            fun compoundWriteBlocked(box: Box<out Int>) {
                box[0] += 42
            }
            """,
            """
            package indexedIn

            class E

            class Box<T> {
                operator fun get(index: Int): T = throw E()
                operator fun set(index: Int, v: T) {}
            }

            fun writeOk(box: Box<in Int>) {
                box[0] = 42
            }

            fun readWide(box: Box<in Int>): Any? = box[0]

            fun readTooNarrow(box: Box<in Int>): Int = box[0]

            fun compoundReadCaptured(box: Box<in Int>) {
                box[0] += 42
            }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)

            // `box[0]` on `Box<out Any>` reads the captured upper bound `Any`,
            // matching `box.get()`.
            let outIndexedRead = try #require(firstExprID(in: ast, path: paths[0], ctx: ctx) { _, expr in
                guard case .indexedAccess = expr else { return false }
                return true
            })
            #expect(sema.bindings.exprType(for: outIndexedRead) == sema.types.anyType)

            // `out` projection forbids the indexed `set` — plain `=` and the
            // `set` half of `+=` alike; `in` accepts writes.
            assertDiagnosticCount("KSWIFTK-SEMA-VAR-OUT", expected: 2, in: ctx)
            // `Box<in Int>` reads a captured type — returning it as `Int` fails.
            assertDiagnosticCount("KSWIFTK-SEMA-0469", expected: 1, in: ctx)
            // `box[0] += v` on `Box<in Int>` reads a captured type on which
            // `plus` does not resolve (kotlinc: unresolved reference '+=').
            assertDiagnosticCount("KSWIFTK-SEMA-0002", expected: 1, in: ctx)
        }
    }

    @Test
    func forLoopOverReadOnlyMapStillRejectsSetValue() throws {
        // KUU-1420 companion: `for (e in map)` over read-only Map yields
        // Map.Entry<K, V> — setValue is not a member, so the write stays
        // rejected (same as kotlinc's unresolved-reference error).
        let source = """
        fun rewrite(map: Map<String, Int>) {
            for (e in map) {
                e.setValue(9)
            }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-VAR-OUT", in: ctx)
    }
}

@Suite
struct UseSiteProjectionConflictTests {
    private let declarations = """
    class Source<out T>
    class Sink<in T>
    class Box<T>
    typealias O<T> = Source<T>
    typealias I<T> = Box<T>
    typealias F<T> = (T) -> Unit
    typealias R<T> = () -> T
    typealias Both<T> = (T) -> T
    typealias Nested<T> = Source<Sink<T>>
    typealias Double<T> = Sink<Sink<T>>
    typealias NestInv<T> = Box<Source<T>>
    typealias Projected<T> = Box<out T>
    typealias Contra<T> = Box<in T>
    typealias FList<T> = (Box<T>) -> Unit
    typealias NestedFunction<T> = ((T) -> Unit) -> Unit
    typealias RFunction<T> = () -> ((T) -> Unit)
    """

    @Test(arguments: [
        "Source<in Int>", "Source<in Nothing>", "Sink<out Int>",
        "O<in Int>", "F<out Int>", "R<in Int>",
        "Both<out Int>", "Both<in Int>", "Nested<out Int>",
        "Double<out Int>", "NestInv<in Int>", "Projected<in Int>",
        "Contra<out Int>", "NestedFunction<out Int>",
    ], [false, true])
    func rejectsConflictingProjection(type: String, local: Bool) throws {
        let use = local ? "fun use() { val value: \(type)? = null }" : "fun use(value: \(type)) {}"
        // Put the use first to exercise variance metadata for forward classes.
        let diagnostics = try check(use + "\n" + declarations)
        #expect(diagnostics.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" }, "\(diagnostics)")
    }

    @Test(arguments: [
        "Source<out Int>", "Sink<in Int>", "Box<out Int>", "Box<in Int>",
        "Source<*>", "Sink<*>", "I<out Int>", "I<in Int>", "I<*>",
        "F<in Int>", "R<out Int>", "Double<in Int>", "Nested<in Int>",
        "NestInv<out Int>", "FList<out Int>", "FList<in Int>",
        "NestedFunction<in Int>", "RFunction<in Int>",
    ], [false, true])
    func preservesLegalProjection(type: String, local: Bool) throws {
        let use = local ? "fun use() { val value: \(type)? = null }" : "fun use(value: \(type)) {}"
        let diagnostics = try check(use + "\n" + declarations)
        #expect(!diagnostics.contains { $0.severity == .error }, "\(diagnostics)")
    }

    @Test(arguments: [
        "typealias Broken<T> = Source<in T>\nclass Source<out T>",
        "typealias Forward<T> = Consumer<out T>\ntypealias Consumer<T> = (T) -> Unit",
    ])
    func rejectsUnusedInvalidAliasBeforeNormalization(source: String) throws {
        let diagnostics = try check(source)
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" }, "\(diagnostics)")
    }

    @Test(arguments: [("A", "out Int", true), ("out A", "in Int", false)])
    func distinguishesInnerOwnArguments(outer: String, argument: String, rejects: Bool) throws {
        let diagnostics = try check("""
        class Outer<\(outer)> {
            inner class Inner<in B>
            private fun use(value: Inner<\(argument)>) {}
        }
        """)
        #expect(diagnostics.contains { $0.severity == .error } == rejects, "\(diagnostics)")
    }

    // `.timeLimit` requires macOS 13+; the package floor is macOS 12, so the
    // trait expression must be type-checked under a macOS 13 context. On older
    // hosts the test is skipped; Linux and macOS 13+ run it normally.
    @available(macOS 13.0, *)
    @Test(.timeLimit(.minutes(1)))
    func sharedExpandedAliasDagIsBounded() throws {
        let (_, symbols, types, interner) = makeSemaModule()
        let name = interner.intern("Pair")
        let pair = symbols.define(kind: .class, name: name, fqName: [name],
                                  declSite: nil, visibility: .public, flags: [])
        types.setNominalTypeParameterVariances([.invariant, .invariant], for: pair)
        var type = types.intType
        for _ in 0..<28 {
            type = types.make(.classType(ClassType(classSymbol: pair,
                                                 args: [.invariant(type), .invariant(type)],
                                                 nullability: .nonNull)))
        }
        let diagnostics = DiagnosticEngine()
        TypeProjectionValidator(symbols: symbols, types: types, interner: interner,
                                diagnostics: diagnostics, range: nil).validate(type: type)
        #expect(!diagnostics.hasError)
    }

    @Test(arguments: [
        ("Carrier<Source<in Int>>", true),
        ("Carrier<Source<out Int>>", false),
        ("Projected<in Int>", true),
    ])
    func validatesSupertypesBeforeAliasProjectionMerging(supertype: String, rejects: Bool) throws {
        let diagnostics = try check("""
        interface Carrier<T>
        interface Source<out T>
        typealias Projected<T> = Carrier<out T>
        interface Subject : \(supertype)
        """)
        #expect(diagnostics.contains { $0.severity == .error } == rejects, "\(diagnostics)")
        if rejects {
            #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" }, "\(diagnostics)")
        }
    }

    @Test
    func importAliasCanShadowBuiltinName() throws {
        let context = try semaContext(
            from: [
            "package custom\nclass Source<out T>",
            "package client\nimport custom.Source as Double\nfun use(value: Double<in Int>) {}",
        ],
            expecting: [.anySeverity("KSWIFTK-SEMA-PROJECTION-CONFLICT", atLeast: true)],
            includeStdlib: false
        )
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" },
                "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: ["unrelated", "client"])
    func invisibleClassifierDoesNotReplaceBuiltin(package: String) throws {
        let visibility = package == "client" ? "private " : ""
        try withTemporaryFiles(contents: [
            "package \(package)\n\(visibility)class Double<T>",
            "package client\nfun use(value: Double) {}",
        ]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let function = try #require(context.symbol("client.use"))
            #expect(sema.symbols.functionSignature(for: function)?.parameterTypes == [sema.types.doubleType])
        }
    }

    @Test(arguments: ["explicit", "wildcard", "root"])
    func builtinRetainsItsImportPriority(kind: String) throws {
        var sources: [String] = []
        let imports: String
        switch kind {
        case "explicit":
            sources.append("package client\nclass Double<T>")
            imports = "import kotlin.Double"
        case "wildcard":
            sources.append("package custom\nclass Double<T>")
            imports = "import custom.*"
        default:
            sources.append("class Double<T>")
            imports = ""
        }
        sources.append("package client\n\(imports)\nfun use(value: Double) {}")
        try withTemporaryFiles(contents: sources) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let function = try #require(context.symbol("client.use"))
            #expect(sema.symbols.functionSignature(for: function)?.parameterTypes == [sema.types.doubleType])
        }
    }

    private func check(_ source: String) throws -> [Diagnostic] {
        var diagnostics: [Diagnostic] = []
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(context)
            diagnostics = context.diagnostics.diagnostics
        }
        return diagnostics
    }
}

@Suite
struct UsePinnedNonLocalReturnTests {
    @Test(arguments: [false, true])
    func bundledUsePinnedRetainsItsInlineBoundary(fromArtifact: Bool) throws {
        if fromArtifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let statements: [(String, Bool)] = [
            ("bytes.usePinned { return bytes[0] }", false),
            ("plain { bytes.usePinned { return bytes[0] } }", true),
            ("bytes.usePinned { plain { return bytes[0] } }", true),
            ("Box().usePinned { return bytes[0] }", true),
        ]
        for (statement, shouldFail) in statements {
            let ctx = try semaContext(from: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.usePinned
            fun plain(block: () -> Unit) { block() }
            class Box { fun usePinned(block: () -> Unit) { block() } }
            fun first(bytes: ByteArray): Byte {
                \(statement)
                return 0.toByte()
            }
            """, expecting: shouldFail ? [.anySeverity("KSWIFTK-SEMA-0042", atLeast: true)] : [], emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: fromArtifact)
            if shouldFail {
                assertHasDiagnostic("KSWIFTK-SEMA-0042", in: ctx)
            } else {
                #expect(!ctx.diagnostics.hasError,
                        Comment(rawValue: ctx.diagnostics.diagnostics.map(\.message).joined(separator: "\n")))
            }
        }
    }

    @Test(arguments: [false, true])
    func capturedReturnIsExpandedThroughUnpin(nested: Bool) throws {
        let statement = nested
            ? "bytes.usePinned { bytes.usePinned { return bytes[0] } }"
            : "bytes.usePinned { return bytes[0] }"
        let ctx = Self.makeContext("""
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.usePinned
        fun first(bytes: ByteArray): Byte {
            \(statement)
        }
        """)
        try runToKIR(ctx)
        let kir = try #require(ctx.kir)
        #expect(kir.arena.declarations.contains {
            guard case let .function(function) = $0 else { return false }
            return function.isInline && function.isInlineOnly
        })
        try LoweringPhase().run(ctx)
        let first = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  function.name == ctx.interner.intern("first") else { return nil }
            return function
        }.first)
        let unpin = try #require(first.body.firstIndex {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "kk_unpin_object"
        })
        #expect(first.body.enumerated().contains { index, instruction in
            if case .returnValue = instruction { return index > unpin }
            return false
        })
        #expect(!first.body.contains {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee).hasPrefix("kk_lambda_")
        })
    }

    @Test(arguments: [
        "bytes.usePinned { return bytes[0] }",
        "return bytes.usePinned { bytes[0] }",
        "bytes.usePinned { pinned -> return pinned.get()[0] }",
        "bytes?.usePinned { return it.get()[0] }; return 0.toByte()",
    ])
    func acceptsInlineReturns(statement: String) throws {
        let nullable = statement.contains("bytes?") ? "?" : ""
        let ctx = Self.makeContext("""
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.usePinned
        fun first(bytes: ByteArray\(nullable)): Byte {
            \(statement)
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, Comment(rawValue: ctx.diagnostics.diagnostics.map(\.message).joined(separator: "\n")))
        let sema = try #require(ctx.sema)
        let call = try #require(sema.bindings.scopeFunctionKinds.first { $0.value == .scopeUsePinned }?.key)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.flags.contains(.inlineFunction) == true)
        #expect(binding.parameterMapping == [0: 0])
    }

    @Test(arguments: [
        "plain { bytes.usePinned { return bytes[0] } }",
        "cross { bytes.usePinned { return bytes[0] } }",
        "no { bytes.usePinned { return bytes[0] } }",
        "bytes.usePinned { plain { return bytes[0] } }",
        "bytes.usePinned { cross { return bytes[0] } }",
        "bytes.usePinned { no { return bytes[0] } }",
    ])
    func rejectsInterveningNonInlineBoundaries(statement: String) throws {
        let ctx = Self.makeContext("""
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.usePinned
        fun plain(block: () -> Unit) { block() }
        inline fun cross(crossinline block: () -> Unit) { block() }
        inline fun no(noinline block: () -> Unit) { block() }
        fun first(bytes: ByteArray): Byte {
            \(statement)
            return 0.toByte()
        }
        """)
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0042", in: ctx)
    }

    @Test(arguments: ["", "inline ", "inline crossinline", "inline noinline"])
    func userMemberKeepsItsOwnInlineContract(modifiers: String) throws {
        let inline = modifiers.contains("inline") ? "inline " : ""
        let parameter = modifiers.contains("crossinline") ? "crossinline "
            : modifiers.contains("noinline") ? "noinline " : ""
        let ctx = Self.makeContext("""
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.usePinned
        class Box {
            \(inline)fun usePinned(\(parameter)block: () -> Int): Int = block()
        }
        fun first(box: Box): Int {
            box.usePinned { return 7 }
            return 0
        }
        """)
        try runSema(ctx)
        if inline.isEmpty || !parameter.isEmpty {
            assertHasDiagnostic("KSWIFTK-SEMA-0042", in: ctx)
        } else {
            #expect(!ctx.diagnostics.hasError, Comment(rawValue: ctx.diagnostics.diagnostics.map(\.message).joined(separator: "\n")))
        }
        let sema = try #require(ctx.sema)
        #expect(!sema.bindings.scopeFunctionKinds.values.contains(.scopeUsePinned))
    }

    // Synthetic cinterop declarations own the inline contract. The backend
    // matrix separately covers bundled sources and real library artifacts.
    private static func makeContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}
