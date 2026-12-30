#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct LateinitKIRTests {
    @Test func testLateinitIsInitializedEmitsRuntimeCheck() throws {
        let source = """
        class Box {
            lateinit var name: String
            fun ready(): Boolean = ::name.isInitialized
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        #expect(!(ctx.diagnostics.hasError),
                       "lateinit isInitialized should compile without errors: \(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "ready", in: module, interner: ctx.interner)
        let calls = kirCalls(in: body)

        #expect(calls.contains { $0.callee == KIRRuntimeFunction.lateinitIsInitialized.name(in: ctx.interner) },
                      "Expected kk_lateinit_is_initialized in ready body, got: \(calls)")
    }

    /// `c::name.isInitialized` on a bound receiver inside the declaring class
    /// must read the backing field directly like `this::name`/`::name` do —
    /// materializing the KProperty0 wrapper instead would invoke the stdlib
    /// `isInitialized` stub (which throws) and, for String properties, a
    /// dangling bridge callee that failed to link (KUU-1391).
    @Test func testBoundReceiverLateinitIsInitializedEmitsRuntimeCheck() throws {
        let source = """
        class C {
            lateinit var name: String
            fun probe(other: C): Boolean = other::name.isInitialized
        }
        lateinit var top: String
        fun main() {
            println(::top.isInitialized)
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        #expect(!(ctx.diagnostics.hasError),
                       "bound lateinit isInitialized should compile without errors: \(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        let probeCalls = kirCalls(
            in: try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        )
        #expect(probeCalls.contains { $0.callee == KIRRuntimeFunction.lateinitIsInitialized.name(in: ctx.interner) },
                "Expected kk_lateinit_is_initialized in probe body, got: \(probeCalls)")
        let mainCalls = kirCalls(
            in: try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        )
        #expect(mainCalls.contains { $0.callee == KIRRuntimeFunction.lateinitIsInitialized.name(in: ctx.interner) },
                "Expected kk_lateinit_is_initialized in main body, got: \(mainCalls)")
    }

    /// `c::name.isInitialized` outside the declaring class has no access to
    /// the private backing field — kotlinc rejects it, so SEMA must too.
    @Test func testBoundReceiverLateinitIsInitializedRejectsForeignScope() throws {
        let source = """
        class C { lateinit var name: String }
        fun main() {
            val c = C()
            println(c::name.isInitialized)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-LATEINIT", atLeast: true)], includeStdlib: true)

        #expect(
            ctx.diagnostics.diagnostics.contains { diagnostic in
                diagnostic.code == "KSWIFTK-SEMA-LATEINIT"
                    && diagnostic.message.contains("not accessible")
            },
            "c::name.isInitialized outside C should reject: \(ctx.diagnostics.diagnostics.map { $0.message })"
        )
    }

    /// `C::name.isInitialized` is an unbound KProperty1 reference; kotlinc
    /// reports `isInitialized` as unresolved (it exists only on KProperty0),
    /// so SEMA must not accept it through the special-case either.
    @Test func testUnboundLateinitIsInitializedIsRejected() throws {
        let source = """
        class C { lateinit var name: String }
        fun check(): Boolean = C::name.isInitialized
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)

        #expect(ctx.diagnostics.hasError,
                "unbound C::name.isInitialized should be rejected: \(ctx.diagnostics.diagnostics.map { $0.message })")
    }

    /// kotlinc rejects `lateinit` on every primitive type; Byte and Short used
    /// to slip through because the check enumerated the primitives by hand.
    @Test func testLateinitRejectsByteAndShortProperties() throws {
        let source = """
        class C {
            lateinit var b: Byte
            lateinit var s: Short
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-LATEINIT", atLeast: true)], includeStdlib: false)
        #expect(ctx.stdlibSemaSnapshot == nil)
        let files = ctx.sourceManager.fileIDs()
        #expect(files.count == 1)
        #expect(files.allSatisfy { ctx.sourceManager.origin(of: $0) == .user })

        let primitiveErrors = ctx.diagnostics.diagnostics.filter { diagnostic in
            diagnostic.code == "KSWIFTK-SEMA-LATEINIT"
                && diagnostic.message.contains("primitive property types")
        }
        #expect(primitiveErrors.count == 2, "\(ctx.diagnostics.diagnostics.map { $0.message })")
    }

    @Test func testKProperty0IsInitializedRejectsValueReceiver() throws {
        let source = """
        import kotlin.reflect.KProperty0

        var value: Int = 7

        fun invalid(property: KProperty0<*>): Boolean = property.isInitialized
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-LATEINIT", atLeast: true)], includeStdlib: true)

        #expect(
            ctx.diagnostics.diagnostics.contains { diagnostic in
                diagnostic.code == "KSWIFTK-SEMA-LATEINIT"
                    && diagnostic.message.contains("property literals")
            },
            "KProperty0.isInitialized should reject value receivers: \(ctx.diagnostics.diagnostics.map { $0.message })"
        )
    }

    /// A lateinit read must leave `thrownResult` unset so the exception takes
    /// the ordinary propagation path; a private thrown slot nobody inspects
    /// turned uncaught reads into a silent `null`.
    @Test func testLateinitReadPropagatesThrowThroughCaller() throws {
        let source = """
        class Box {
            lateinit var name: String
            fun read(): String = name
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(ctx.stdlibSemaSnapshot == nil)
        let files = ctx.sourceManager.fileIDs()
        #expect(files.count == 1)
        #expect(files.allSatisfy { ctx.sourceManager.origin(of: $0) == .user })

        #expect(!ctx.diagnostics.hasError,
                "lateinit read should compile without errors: \(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "read", in: module, interner: ctx.interner)
        let getOrThrow = kirCalls(to: .lateinitGetOrThrow, in: body, interner: ctx.interner)
        #expect(getOrThrow.count == 1, "Expected one kk_lateinit_get_or_throw call: \(body)")
        #expect(getOrThrow.allSatisfy { $0.canThrow && $0.thrownResult == nil },
                "Lateinit reads must propagate exceptions without a private thrownResult slot")
    }

    /// The null sentinel is seeded at constructor entry, before the superclass
    /// constructor runs, so an assignment made by a virtual call from a
    /// superclass `init` block survives the subclass's own initialization.
    @Test func testLateinitSentinelStorePrecedesSuperConstructorCall() throws {
        let source = """
        abstract class Base {
            init { setup() }
            abstract fun setup()
        }
        class Derived : Base() {
            lateinit var s: String
            override fun setup() { s = "ready" }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(ctx.stdlibSemaSnapshot == nil)
        let files = ctx.sourceManager.fileIDs()
        #expect(files.count == 1)
        #expect(files.allSatisfy { ctx.sourceManager.origin(of: $0) == .user })
        #expect(!(ctx.diagnostics.hasError), "\(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "Derived", in: module, interner: ctx.interner)
        let calls = kirCalls(in: body)
        let sema = try #require(ctx.sema)
        let base = try #require(ctx.symbol("Base"))
        let superCallIndex = try #require(calls.first {
            guard let symbol = $0.symbol else { return false }
            return sema.symbols.symbol(symbol)?.kind == .constructor
                && sema.symbols.parentSymbol(for: symbol) == base
        }?.index, "No super constructor call in \(calls)")
        let fieldStoreIndices = kirCalls(to: .arraySet, in: body, interner: ctx.interner).map(\.index)
        #expect(fieldStoreIndices.count == 1, "Expected exactly one sentinel store: \(calls)")
        #expect(fieldStoreIndices.allSatisfy { $0 < superCallIndex },
                "Sentinel store must precede the super constructor call: \(calls)")
    }

    /// Singleton storage is a zero-initialized global, so the lazy initializer
    /// must seed the null sentinel for a lateinit member.
    @Test func testObjectAndCompanionLazyInitSeedLateinitSentinel() throws {
        let source = """
        object Cfg {
            lateinit var name: String
        }
        class Host {
            companion object {
                lateinit var label: String
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(ctx.stdlibSemaSnapshot == nil)
        let files = ctx.sourceManager.fileIDs()
        #expect(files.count == 1)
        #expect(files.allSatisfy { ctx.sourceManager.origin(of: $0) == .user })
        #expect(!(ctx.diagnostics.hasError), "\(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        let lazyInits = findAllKIRFunctions(in: module).filter { function in
            let name = ctx.interner.resolve(function.name)
            return name.hasPrefix("__object_lazy_init_") || name.hasPrefix("__companion_lazy_init_")
        }
        #expect(lazyInits.count == 2, "Expected object and companion lazy initializers")
        for function in lazyInits {
            let seedsNull = function.body.contains { instruction in
                if case .constValue(_, .null) = instruction { return true }
                return false
            }
            #expect(seedsNull, "\(ctx.interner.resolve(function.name)) must seed the lateinit sentinel")
        }
    }

    /// Object-literal members carry the lateinit flag, so reads are wrapped
    /// and `::p.isInitialized` type-checks.
    @Test func testObjectLiteralLateinitMemberIsRecognized() throws {
        let source = """
        interface Probe {
            fun ready(): Boolean
            fun read(): String
        }
        open class Base(val seed: Int)
        fun beforeSuper(): Int = 3
        fun afterSuper(): Int = 5
        fun make(): Probe = object : Base(beforeSuper()), Probe {
            lateinit var v: String
            val initialized = afterSuper()
            override fun ready() = this::v.isInitialized
            override fun read() = v
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!(ctx.diagnostics.hasError), "\(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        // `Probe.read` is also a (bodiless) KIR function; pick the override.
        let readCalls = findAllKIRFunctions(in: module)
            .filter { $0.name == ctx.interner.intern("read") }
            .flatMap { kirCalls(in: $0.body) }
        #expect(readCalls.contains { $0.callee == KIRRuntimeFunction.lateinitGetOrThrow.name(in: ctx.interner) }, "\(readCalls)")
        let makeCalls = kirCalls(
            in: try findKIRFunctionBody(named: "make", in: module, interner: ctx.interner)
        )
        #expect(makeCalls.contains { $0.callee == KIRRuntimeFunction.arraySet.name(in: ctx.interner) }, "Object literal must seed the sentinel: \(makeCalls)")
        let sema = try #require(ctx.sema)
        let before = try #require(ctx.symbol("beforeSuper"))
        let after = try #require(ctx.symbol("afterSuper"))
        let base = try #require(ctx.symbol("Base"))
        let beforeIndex = try #require(makeCalls.first { $0.symbol == before }?.index)
        let superIndex = try #require(makeCalls.first { call in
            guard let symbol = call.symbol else { return false }
            return sema.symbols.symbol(symbol)?.kind == .constructor
                && sema.symbols.parentSymbol(for: symbol) == base
        }?.index)
        let afterIndex = try #require(makeCalls.first { $0.symbol == after }?.index)
        let stores = makeCalls.filter { $0.callee == KIRRuntimeFunction.arraySet.name(in: ctx.interner) }
        #expect(stores.contains { !$0.canThrow && $0.index < beforeIndex })
        #expect(beforeIndex < superIndex)
        #expect(superIndex < afterIndex)
        #expect(stores.contains { $0.canThrow && $0.index > afterIndex })
    }
}

@Suite
struct LocalLateinitTests {
    private func context(_ source: String, useLibrary: Bool = false,
                         includeStdlib: Bool = true) throws -> CompilationContext {
        if useLibrary { TestStdlibCache.shared.prepare() }
        let library = useLibrary
            ? try #require(CompilerOptions.defaultStdlibLibraryPath,
                           "Library mode must use the published stdlib artifact") : nil
        if let library {
            var isDirectory: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: library, isDirectory: &isDirectory))
            #expect(isDirectory.boolValue)
            let directory = URL(fileURLWithPath: library, isDirectory: true)
            #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("manifest.json").path))
            #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("metadata.bin").path))
        }
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: includeStdlib,
                                         stdlibLibraryPath: library, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        #expect(ctx.options.stdlibLibraryPath == library)
        #expect(ctx.options.includeStdlib == (includeStdlib && !useLibrary))
        return ctx
    }

    private func fixture(_ name: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appendingPathComponent("Tests/SharedFixtures/Kotlin/" + name), encoding: .utf8)
    }

    @Test func preservesLateinitInBlockAndLambdaASTAndDefaultsOrdinaryLocalToFalse() throws {
        let source = """
        fun make() {
            lateinit var direct: String
            var ordinary: String
            val nested = { lateinit var captured: String; captured }
        }
        """
        let ctx = try context(source, includeStdlib: false)
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let flags = Dictionary(uniqueKeysWithValues: ast.arena.exprs.compactMap { expr -> (String, Bool)? in
            guard case let .localDecl(name, _, _, _, _, isLateinit, _) = expr else { return nil }
            return (ctx.interner.resolve(name), isLateinit)
        })
        #expect(flags == ["direct": true, "ordinary": false, "nested": false, "captured": true])
        // `default: false` is also part of the programmatic AST API.
        let range = SourceRange(start: SourceLocation(file: .invalid, offset: 0),
                                end: SourceLocation(file: .invalid, offset: 1))
        let generated = Expr.localDecl(name: ctx.interner.intern("generated"), isMutable: true,
                                       typeAnnotation: nil, initializer: nil, range: range)
        guard case let .localDecl(_, _, _, _, _, isLateinit, _) = generated else {
            Issue.record("Expected local declaration"); return
        }
        #expect(!isLateinit)
    }

    @Test
    func acceptsOriginalRuntimeOracleAndRetainsLateinitSymbolFlags() throws {
        let ctx = try context(try fixture("local_lateinit_runtime.kt"), useLibrary: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let input = try #require(ctx.options.inputs.first)
        let sourceFile = try #require(ctx.sourceManager.fileID(forPath: input))
        let declarations: [(String, SymbolID)] = try ast.arena.exprs.enumerated().compactMap { index, expr in
            guard case let .localDecl(name, _, _, _, _, true, range) = expr,
                  range.start.file == sourceFile else { return nil }
            let id = ExprID(rawValue: Int32(index))
            let symbol = try #require(sema.bindings.identifierSymbols[id])
            return (ctx.interner.resolve(name), symbol)
        }
        #expect(Set(declarations.map(\.0)) == ["local", "captured", "assigned", "callback"])
        for (_, symbol) in declarations {
            let info = try #require(sema.symbols.symbol(symbol))
            #expect(info.kind == .local)
            #expect(info.flags.contains([.mutable, .lateinitProperty]))
            let type = try #require(sema.symbols.propertyType(for: symbol))
            #expect(sema.types.nullability(of: type) == .nonNull)
        }
    }

    @Test func preservesOrdinaryUninitializedErrorsAndRejectsInvalidLateinitForms() throws {
        // These exact nine functions also have a pinned Kotlin/JVM rejection
        // receipt; this test verifies the candidate's diagnostic classification.
        let source = """
        fun ordinaryVal() { val ordinaryVal: String; println(ordinaryVal) }
        fun ordinaryVar() { var ordinaryVar: String; println(ordinaryVar) }
        fun ordinaryCapture() { var ordinaryCapture: String; val reader = { ordinaryCapture }; println(reader()) }
        fun invalidVal() { lateinit val invalidVal: String }
        fun invalidNullable() { lateinit var invalidNullable: String? }
        fun invalidInt() { lateinit var invalidInt: Int }
        fun invalidByte() { lateinit var invalidByte: Byte }
        fun invalidShort() { lateinit var invalidShort: Short }
        fun invalidInitializer() { lateinit var invalidInitializer: String = "x" }
        """
        let ctx = try context(source)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 9, "\(errors)")
        let ordinary = errors.filter { $0.code == "KSWIFTK-SEMA-0031" }
        #expect(ordinary.count == 3, "\(ordinary)")
        for name in ["ordinaryVal", "ordinaryVar", "ordinaryCapture"] {
            #expect(ordinary.filter { $0.message.contains("'" + name + "'") }.count == 1)
        }
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0418" }.count == 1,
                "The existing parser's invalid-val diagnostic must not be duplicated")
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-LATEINIT" }.count == 5)
        // Bind each invalid declaration to its own diagnostic range, so a
        // duplicate diagnostic cannot compensate for a silently accepted form.
        let ast = try #require(ctx.ast)
        let input = try #require(ctx.options.inputs.first)
        let sourceFile = try #require(ctx.sourceManager.fileID(forPath: input))
        for expr in ast.arena.exprs {
            guard case let .localDecl(name, _, _, _, _, true, range) = expr,
                  range.start.file == sourceFile else { continue }
            let expected = ctx.interner.resolve(name) == "invalidVal"
                ? "KSWIFTK-SEMA-0418" : "KSWIFTK-SEMA-LATEINIT"
            #expect(errors.filter { diagnostic in
                diagnostic.code == expected && diagnostic.primaryRange.map { range.contains($0) } == true
            }.count == 1, "Expected one declaration-specific diagnostic for \(ctx.interner.resolve(name))")
        }
    }

    @Test func seedsDirectStorageAndChecksReadsWithOrdinaryExceptionPropagation() throws {
        let ctx = try context("""
        fun readDirect(): String { lateinit var value: String; return value }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "readDirect", in: module, interner: ctx.interner)
        let checks = kirCalls(to: .lateinitGetOrThrow, in: body, interner: ctx.interner)
        #expect(checks.count == 1)
        let check = try #require(checks.first)
        #expect(check.canThrow && check.thrownResult == nil)
        try #require(check.arguments.count == 2)
        let value = try #require(check.arguments.first)
        let seeds = body.enumerated().compactMap { index, instruction -> Int? in
            guard case let .copy(from, to) = instruction, to == value,
                  case .null = module.arena.expr(from) else { return nil }
            return index
        }
        #expect(seeds.count == 1 && seeds.allSatisfy { $0 < check.index },
                "The checked read must receive the declaration's stable sentinel slot")
        #expect(module.arena.expr(check.arguments[1]) == .stringLiteral(ctx.interner.intern("value")))
    }

    @Test func capturesRawStringCellAndChecksOnlyInsideEscapingReader() throws {
        let ctx = try context("""
        fun makeReader(): () -> String {
            lateinit var captured: String
            return { captured }
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let maker = try findKIRFunctionBody(named: "makeReader", in: module, interner: ctx.interner)
        #expect(kirCalls(to: .lateinitGetOrThrow, in: maker, interner: ctx.interner).isEmpty,
                "Declaring and capturing the sentinel must not throw")
        let creation = try #require(kirFunctionCreationCalls(in: maker, interner: ctx.interner).first)
        let cellStore = try #require(kirCalls(to: .arraySet, in: maker, interner: ctx.interner).first)
        #expect(cellStore.index < creation.index)
        try #require(cellStore.arguments.count == 3)
        let rawSeed = cellStore.arguments[2]
        #expect(maker.contains { instruction in
            guard case let .copy(from, to) = instruction, to == rawSeed else { return false }
            return module.arena.expr(from) == .null
        }, "String capture must receive the raw sentinel slot")
        let readerBodies = findAllKIRFunctions(in: module).filter { function in
            kirCalls(to: .lateinitGetOrThrow, in: function.body, interner: ctx.interner).contains { call in
                call.arguments.count == 2
                    && module.arena.expr(call.arguments[1]) == .stringLiteral(ctx.interner.intern("captured"))
            }
        }
        #expect(readerBodies.count == 1)
        let reader = try #require(readerBodies.first)
        let check = try #require(kirCalls(to: .lateinitGetOrThrow, in: reader.body, interner: ctx.interner).first)
        #expect(check.canThrow && check.thrownResult == nil)
        try #require(check.arguments.count == 2)
        let cellLoads = kirCalls(to: .arrayGetInbounds, in: reader.body, interner: ctx.interner)
        #expect(cellLoads.contains { $0.index < check.index && $0.result == check.arguments[0] },
                "Every closure invocation checks the live cell's contents")
    }

    @Test func checksCompoundAndReceiverCallableShortcutReads() throws {
        let ctx = try context("""
        fun compound() { lateinit var text: String; text += "x" }
        fun receiverCall(): String {
            lateinit var action: String.() -> String
            return "receiver".action()
        }
        fun safeReceiverCall(receiver: String?): String? {
            lateinit var action: String.() -> String
            return receiver?.action()
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        for name in ["compound", "receiverCall", "safeReceiverCall"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let checks = kirCalls(to: .lateinitGetOrThrow, in: body, interner: ctx.interner)
            #expect(checks.count == 1, "\(name): \(body)")
            #expect(checks.allSatisfy { $0.canThrow && $0.thrownResult == nil })
            if name == "safeReceiverCall" {
                let callLabel = try #require(body.compactMap { instruction -> Int32? in
                    if case let .jumpIfNotNull(_, target) = instruction { return target }
                    return nil
                }.first)
                let nonNullStart = try #require(body.enumerated().first { _, instruction in
                    if case let .label(label) = instruction { return label == callLabel }
                    return false
                }?.offset)
                #expect(checks.allSatisfy { $0.index > nonNullStart },
                        "A null receiver must skip the lateinit callable read")
            }
        }
    }

    @Test
    func acceptsProvenNonNullGenericBounds() throws {
        let ctx = try context("""
        fun <T : Any> validAny(input: T): T {
            lateinit var value: T; value = input; return value
        }
        fun <T : U, U : Any> validTransitive(input: T): T {
            lateinit var value: T; value = input; return value
        }
        fun <T : Comparable<T>> validSelfBound(input: T): T {
            lateinit var value: T; value = input; return value
        }
        fun validUnit() { lateinit var value: Unit }
        fun validNothing() { lateinit var value: Nothing }
        """, useLibrary: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsNullableUpperBoundsAndDirectValueClass() throws {
        let ctx = try context("""
        fun <T> invalidDefault() { lateinit var defaultBound: T }
        fun <T : Any?> invalidNullable() { lateinit var nullableBound: T }
        fun <T : U, U> invalidTransitive() { lateinit var transitiveBound: T }
        @JvmInline value class InlineValue(val word: Long)
        fun invalidValueClass() { lateinit var inlineValue: InlineValue }
        """, useLibrary: true)
        try runSema(ctx)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 4, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-LATEINIT" })
        let input = try #require(ctx.options.inputs.first)
        let sourceFile = try #require(ctx.sourceManager.fileID(forPath: input))
        var checkedNames: Set<String> = []
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .localDecl(name, _, _, _, _, true, range) = expr,
                  range.start.file == sourceFile,
                  sema.bindings.identifierSymbols[ExprID(rawValue: Int32(index))] != nil
            else { continue }
            checkedNames.insert(ctx.interner.resolve(name))
            #expect(errors.filter {
                $0.code == "KSWIFTK-SEMA-LATEINIT"
                    && $0.primaryRange.map { range.contains($0) } == true
            }.count == 1)
        }
        #expect(checkedNames == ["defaultBound", "nullableBound", "transitiveBound", "inlineValue"])
    }

    @Test func recursiveBoundProofNeedsConcreteNonNullEvidence() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let first = symbols.define(kind: .typeParameter, name: interner.intern("T"),
                                   fqName: [interner.intern("T")], declSite: nil, visibility: .private)
        let second = symbols.define(kind: .typeParameter, name: interner.intern("U"),
                                    fqName: [interner.intern("U")], declSite: nil, visibility: .private)
        let firstType = types.make(.typeParam(TypeParamType(symbol: first, nullability: .nonNull)))
        let secondType = types.make(.typeParam(TypeParamType(symbol: second, nullability: .nonNull)))
        #expect(!lateinitTypeIsDefinitelyNonNull(firstType, sema: sema))
        symbols.setTypeParameterUpperBounds([firstType], for: first)
        #expect(!lateinitTypeIsDefinitelyNonNull(firstType, sema: sema))
        symbols.setTypeParameterUpperBounds([secondType], for: first)
        symbols.setTypeParameterUpperBounds([firstType], for: second)
        #expect(!lateinitTypeIsDefinitelyNonNull(firstType, sema: sema))
        symbols.setTypeParameterUpperBounds([firstType, types.anyType], for: second)
        #expect(lateinitTypeIsDefinitelyNonNull(firstType, sema: sema))
        let nullableFirst = types.make(.typeParam(TypeParamType(symbol: first, nullability: .nullable)))
        #expect(!lateinitTypeIsDefinitelyNonNull(nullableFirst, sema: sema))
    }
}
#endif
