@testable import CompilerBackend
import Foundation
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct CallableReferenceExplicitInvokeExecutionTests {
    @Test(arguments: [false, true], [
        "implicitConcrete", "implicitAlias", "implicitLabel", "nominal", "unbound",
        "cinteropAlias", "cinteropConcrete", "cinteropUnbound", "wrongInvariant", "unresolvedBare",
    ])
    func implicitGenericPropertyReferenceSpecializesSelectedReceiver(imported: Bool, mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("ImplicitProperty.kklib")
        let cinterop = mode.hasPrefix("cinterop")
        func addDeclarations(_ ctx: CompilationContext) throws {
            if cinterop {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for suffix in ["/internal/Annotations.kt", "/cinterop/VariablePointer.kt", "/cinterop/GenericPrimitiveVars.kt"] {
                    let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
                    _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
                }
            } else {
                _ = ctx.sourceManager.addFile(path: "__bundled_model/Implicit.kt", contents: Data("""
                    package model
                    open class V
                    class B<T> : V()
                    typealias BV = B<Int>
                    class P<T : V>(val x: T)
                    val <T : V> T.item: P<T> get() = P(this)
                    val V.label: Int get() = 42
                    class Other(val item: Int)
                    """.utf8), origin: .bundledStdlib)
            }
        }
        if imported {
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [], moduleName: "ImplicitProperty", emit: .library,
                outputPath: artifact.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            try addDeclarations(ctx)
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError)
            try CodegenPhase().run(ctx)
        }
        let path = "/virtual/implicit-property-reference.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], emit: .llvmIR,
            outputPath: directory.appendingPathComponent("reference.ll").path, includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { try addDeclarations(ctx) }
        let declaration = switch mode {
        case "implicitConcrete": "fun B<Int>.ref(): () -> P<B<Int>> = ::item"
        case "implicitAlias": "fun BV.ref(): () -> P<BV> = ::item"
        case "implicitLabel": "fun B<Int>.ref(): () -> Int = ::label"
        case "nominal": "fun Other.ref(): () -> Int = ::item"
        case "unbound": "fun ref(): (B<Int>) -> P<B<Int>> = B<Int>::item"
        case "cinteropAlias": "fun BooleanVar.ref(): () -> CPointer<BooleanVar> = ::ptr"
        case "cinteropConcrete": "fun BooleanVarOf<Boolean>.ref(): () -> CPointer<BooleanVarOf<Boolean>> = ::ptr"
        case "cinteropUnbound": "fun ref(): (BooleanVarOf<Boolean>) -> CPointer<BooleanVarOf<Boolean>> = BooleanVarOf<Boolean>::ptr"
        case "wrongInvariant": "fun B<Int>.ref(): () -> P<B<String>> = ::item"
        default: "fun ref(): () -> P<B<Int>> = ::item"
        }
        let imports = cinterop ? "@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)\nimport kotlinx.cinterop.*\n" : "import model.*\n"
        _ = ctx.sourceManager.addFile(path: path, contents: Data((imports + declaration).utf8))
        try runToKIR(ctx)
        if mode == "wrongInvariant" || mode == "unresolvedBare" {
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.contains { $0.code == (mode == "wrongInvariant" ? "KSWIFTK-SEMA-0469" : "KSWIFTK-SEMA-0022") })
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let reference = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .callableRef = ast.arena.expr($0) { return true }; return false
        })
        let propertyName = cinterop ? "kotlinx.cinterop.ptr" : mode == "implicitLabel" ? "model.label" : mode == "nominal" ? "model.Other.item" : "model.item"
        let property = try #require(ctx.symbol(propertyName))
        #expect(sema.bindings.identifierSymbol(for: reference) == property)
        let unbound = mode == "unbound" || mode == "cinteropUnbound"
        #expect(sema.bindings.isUnboundCallableRef(reference) == unbound)
        let receiverType: TypeID
        if unbound, case let .callableRef(receiver?, _, _) = ast.arena.expr(reference) {
            receiverType = try #require(sema.bindings.exprType(for: receiver))
        } else {
            receiverType = try #require(sema.bindings.implicitReceiverMemberReceiverType(for: reference))
        }
        guard case let .functionType(functionType) = sema.types.kind(of: try #require(sema.bindings.exprType(for: reference))) else {
            Issue.record("Expected contextual function type")
            return
        }
        #expect(functionType.params == (unbound ? [receiverType] : []))
        if mode == "implicitLabel" || mode == "nominal" {
            #expect(functionType.returnType == sema.types.intType)
            return
        }
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let binding = try #require(sema.bindings.callableReferenceBinding(for: reference))
        #expect(binding.chosenCallee == getter)
        #expect(binding.substitutedTypeArguments == [receiverType])
        guard case let .classType(resultType) = sema.types.kind(of: functionType.returnType) else {
            Issue.record("Expected instantiated result")
            return
        }
        #expect(resultType.classSymbol == ctx.symbol(cinterop ? "kotlinx.cinterop.CPointer" : "model.P"))
        #expect(resultType.args == [.invariant(receiverType)])
        let kir = try #require(ctx.kir)
        let ref = try findKIRFunction(named: "ref", in: kir, interner: ctx.interner)
        if !unbound {
            let actualReceiver = try #require(ref.params.first)
            #expect(ref.params.count == 1)
            #expect(ref.body.contains {
                guard case let .call(_, callee, args, _, _, _, _, _) = $0,
                      ctx.interner.resolve(callee) == "kk_array_set", args.count == 3 else { return false }
                return kir.arena.expr(args[2]) == .symbolRef(actualReceiver.symbol)
            })
        }
        let getterThunk = try #require(findAllKIRFunctions(in: kir).first {
            ctx.interner.resolve($0.name).hasPrefix("kk_lambda_property_getter_" + String(property.rawValue))
        })
        #expect(getterThunk.params.count == 1)
        #expect(getterThunk.body.contains {
            guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
            return symbol == getter && args.count == 1
        })
        if cinterop {
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try #require(!ctx.diagnostics.hasError)
            let llvm = try String(contentsOfFile: try #require(ctx.generatedLLVMIRPath), encoding: .utf8)
            let calls = llvm.split(separator: "\n").filter { $0.contains("call") && $0.contains("@kk_cvar_ptr(") }
            #expect(!calls.isEmpty)
            #expect(calls.allSatisfy { line in
                guard let start = line.range(of: "@kk_cvar_ptr(")?.upperBound,
                      let end = line[start...].firstIndex(of: ")") else { return false }
                let operands = line[start..<end]
                return operands.hasPrefix("i64 ") && !operands.contains(",")
            })
        }
    }

    private var repository: URL {
        backendIntegrationRepositoryRoot(from: #filePath)
    }

    private func fixture() throws -> String {
        try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/callable_reference_explicit_invoke.kt"), encoding: .utf8)
    }

    // Verified against kotlinc 2.4.20 for both the standalone source and
    // separate producer/consumer compilation of the same declarations.
    private let expectedOutput = """
    7
    7
    add
    7
    5
    12
    13
    7
    8
    10
    12
    generic
    14
    15
    127
    7
    null
    7
    null
    9
    21
    9
    add
    9
    16
    applyOne
    22
    13
    31
    12
    true
    """ + "\n"

    @Test
    func chainedExtensionPropertyReferenceInvokesCapturedFunction() throws {
        let source = """
        val (Int.() -> String).foo: String get() = this(1)
        fun Int.test1(): String = "O"

        fun main() {
            val direct: Int.() -> String = Int::test1
            val chained = Int::test1::foo
            if (direct(1) != "O" || chained() != "O") {
                val failure: Any = null!!
            }
        }
        """
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("reference.kt").path
        let output = directory.appendingPathComponent("reference").path
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ChainedExtensionPropertyReference",
            inputs: [input],
            outputPath: output,
            emit: .executable,
            target: TargetTriple.hostDefault(),
            optLevel: .O0,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "O\(0): \(result.stderr)")
        #expect(result.stderr.isEmpty, "O\(0)")
    }

    // An ordinary public function may be auto-inlined within its own module,
    // but a separately compiled caller must still be able to invoke its
    // exported entry point through a callable reference.
    @Test
    func publicHigherOrderLibraryFunctionsRemainCallableWithoutStdlib() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let producer = directory.appendingPathComponent("producer.kt").path
        let library = directory.appendingPathComponent("SmallProducer").path
        try """
        package publichof
        fun runCallback(block: () -> Int): Int = block()
        fun runAt(value: Int, block: (Int) -> Int): Int = block(value)
        private fun hidden(block: () -> Int): Int = block()
        fun privateControl(): Int = hidden { 18 }
        """.write(toFile: producer, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "SmallProducer", inputs: [producer], outputPath: library,
            emit: .library, target: TargetTriple.hostDefault(), optLevel: .O0,
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )))

        let consumer = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try """
        import publichof.*
        fun main() {
            val f = ::runCallback
            val direct = f.invoke { 7 }
            val normal = runCallback { 8 }
            val g = ::runAt
            val withArgument = g.invoke(10) { it + 2 }
            var captured = 30
            val callback = { ++captured }
            val result = f.invoke(callback)
            val privateResult = privateControl()
            if (direct != 7 || normal != 8 || withArgument != 12 ||
                result != 31 || captured != 31 || privateResult != 18) {
                val failure: Any = null!!
            }
        }
        """.write(toFile: consumer, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "SmallConsumer", inputs: [consumer], outputPath: output,
            emit: .executable, searchPaths: [library + ".kklib"], target: TargetTriple.hostDefault(),
            optLevel: .O0, includeStdlib: false, allowDefaultStdlibLibrary: false
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stderr.isEmpty)
    }

    @Test
    func libraryExportsInferredReferenceSignature() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try fixture()
        let boundary = try #require(source.range(of: "fun main() {"))
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        let producer = directory.appendingPathComponent("producer.kt").path
        let library = directory.appendingPathComponent("CallableReferenceProducer").path
        try ("package producer\n" + String(source[..<boundary.lowerBound]))
            .write(toFile: producer, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "CallableReferenceProducer", inputs: [producer], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let consumer = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("import producer.*\n" + String(source[boundary.lowerBound...]))
            .write(toFile: consumer, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "CallableReferenceConsumer", inputs: [consumer], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expectedOutput)
    }
}

@Suite
struct OrdinaryCallableReferenceExtensionScopeTests {
    private static let producer = """
        package outer
        class Box
        fun Box.choose(callback: (Int) -> String): Int = callback(1).length
        """
    private static let consumer = """
        package consumer
        import outer.Box
        import outer.choose
        fun directBody(x: Int): String = x.toString()
        class Bound { fun body(x: Int): String = x.toString() }
        fun <T> genericBody(x: T): String = x.toString()
        fun lower(b: Box): Int {
            fun Box.choose(callback: (String) -> String): String = callback("wrong")
            return b.choose(::directBody)
        }
        fun lowerSafe(b: Box?, obj: Bound): Int? {
            fun Box.choose(callback: (String) -> String): String = callback("wrong")
            return b?.choose(obj::body)
        }
        fun lexical(b: Box): String {
            fun Box.choose(callback: (Int) -> String): String = callback(4)
            return b.choose(::directBody)
        }
        fun genericLexical(b: Box): String {
            fun Box.choose(callback: (Int) -> String): String = callback(4)
            return b.choose(::genericBody)
        }
        """
    private static let invalid = """
        package consumer
        import outer.Box
        import outer.choose
        fun incompatible(x: String): String = x
        fun wrong(b: Box) = b.choose(::incompatible)
        fun missing(b: Box) = b.choose(::notDeclared)
        """

    @Test
    func ordinarySourceScopesRejectInapplicableConcreteReferenceExpectation() throws {
        let ctx = try semaContext(from: [Self.producer, Self.consumer], includeStdlib: false)
        try check(ctx)
    }

    @Test
    func ordinarySourceMalformedReferencesRemainRejected() throws {
        let invalid = try semaContext(from: [Self.producer, Self.invalid],
            expecting: [.error(atLeast: true)], includeStdlib: false)
        try checkInvalid(invalid)
    }

    @Test
    func ordinaryImportedScopesRejectInapplicableConcreteReferenceExpectation() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let library = dir.appendingPathComponent("ReferenceScopes.kklib")
        try withTemporaryFile(contents: Self.producer) { input in
            let options = CompilerOptions(moduleName: "ReferenceScopes", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: Self.consumer) { input in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }

    @Test
    func ordinaryImportedMalformedReferencesRemainRejected() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let library = dir.appendingPathComponent("ReferenceScopes.kklib")
        try withTemporaryFile(contents: Self.producer) { input in
            let options = CompilerOptions(moduleName: "ReferenceScopes", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: Self.invalid) { input in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            try checkInvalid(ctx)
        }
    }

    @Test
    func propertyAndConstructorReferenceAlternativesRemainAvailable() throws {
        let source = """
            package consumer
            import outer.Box
            class Constructed(val x: Int)
            val prop: String = "property"
            fun constructor(b: Box): Int {
                fun Box.make(cb: (Int) -> Constructed): Int = cb(2).x
                return b.make(::Constructed)
            }
            fun property(b: Box): String {
                fun Box.read(cb: () -> String): String = cb()
                return b.read(::prop)
            }
            """
        let ctx = try semaContext(from: [Self.producer, source], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = Set(["make", "read"].map(ctx.interner.intern))
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            if case let .memberCall(_, name, _, _, _) = expression, names.contains(name) {
                return ExprID(rawValue: Int32(index))
            }
            return nil
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
        #expect(calls.compactMap { sema.bindings.exprType(for: $0) } == [
            sema.types.intType, sema.types.stringType,
        ])
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.flags.contains(.localFunction))
        }
    }

    private func check(_ ctx: CompilationContext) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("choose")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == name ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
        #expect(calls.count == 4)
        #expect(calls.compactMap { sema.bindings.exprType(for: $0) } == [
            sema.types.intType, sema.types.makeNullable(sema.types.intType),
            sema.types.stringType, sema.types.stringType,
        ])
        for (index, call) in calls.enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            if index < 2 {
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["outer", "choose"])
            } else {
                #expect(symbol.flags.contains(.localFunction))
            }
        }
    }

    private func checkInvalid(_ ctx: CompilationContext) throws {
        let ast = try #require(ctx.ast)
        let refs = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            if case .callableRef = expression { return ExprID(rawValue: Int32(index)) }
            return nil
        }
        #expect(refs.count == 2)
        for ref in refs {
            let range = try #require(ast.arena.exprRange(ref))
            #expect(ctx.errorDiagnostics.contains { $0.primaryRange.map(range.contains) == true })
        }
    }
}

@Suite
struct FlatMapCallableReferenceScopeTests {
    private func producer(compatible: Bool) -> String {
        """
        package provider
        fun List<Int>.flatMap(transform: (\(compatible ? "Int" : "String")) -> Iterable<Int>): String = "lexical"
        """
    }

    private func consumer(compatible: Bool) -> String {
        let result = compatible ? "String" : "List<Int>"
        let extra = compatible ? """
            fun <T> genericBody(x: T): Iterable<Int> = null!!
            fun defaulted(x: Int, suffix: String = ""): Iterable<Int> = null!!
            fun generic(xs: List<Int>): String = xs.flatMap(::genericBody)
            fun adapted(xs: List<Int>): String = xs.flatMap(::defaulted)
            """ : ""
        return """
            package consumer
            import provider.flatMap
            fun body(x: Int): Iterable<Int> = null!!
            class Bound { fun body(x: Int): Iterable<Int> = null!! }
            fun direct(xs: List<Int>): \(result) = xs.flatMap(::body)
            fun safe(xs: List<Int>?): \(result)? = xs?.flatMap(::body)
            fun named(xs: List<Int>): \(result) = xs.flatMap(transform = ::body)
            fun bound(xs: List<Int>, b: Bound): \(result) = xs.flatMap(b::body)
            \(extra)
            """
    }

    private func addBundledDeclaration(_ ctx: CompilationContext) -> FileID {
        ctx.sourceManager.addFile(
            path: "__bundled_kotlin/collections/FlatMapFixture.kt",
            contents: Data("""
                package kotlin.collections
                inline fun <T, R> Iterable<T>.flatMap(transform: (T) -> Iterable<R>): List<R> = null!!
                """.utf8), origin: .bundledStdlib
        )
    }

    @Test(arguments: [true, false])
    func ordinaryReferenceScopeWithSource(compatible: Bool) throws {
        try withTemporaryFile(contents: producer(compatible: compatible)) { provider in
            try withTemporaryFile(contents: consumer(compatible: compatible)) { input in
                let ctx = CompilerTestSupport.makeCompilationContext(inputs: [provider, input],
                    includeStdlib: false, allowDefaultStdlibLibrary: false)
                let bundled = addBundledDeclaration(ctx)
                try runSema(ctx)
                try check(ctx, compatible: compatible, bundled: bundled, imported: false)
            }
            try withTemporaryFile(contents: unknownReference) { input in
                let ctx = CompilerTestSupport.makeCompilationContext(inputs: [provider, input],
                    includeStdlib: false, allowDefaultStdlibLibrary: false)
                _ = addBundledDeclaration(ctx)
                try runSema(ctx)
                try checkUnknown(ctx)
            }
        }
    }

    @Test(arguments: [true, false])
    func ordinaryReferenceScopeWithFreshProjectArtifact(compatible: Bool) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let library = dir.appendingPathComponent("FlatMapProvider.kklib")
        try withTemporaryFile(contents: producer(compatible: compatible)) { provider in
            let options = CompilerOptions(moduleName: "FlatMapProvider", inputs: [provider],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: consumer(compatible: compatible)) { input in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let bundled = addBundledDeclaration(ctx)
            try runSema(ctx)
            try check(ctx, compatible: compatible, bundled: bundled, imported: true)
        }
        try withTemporaryFile(contents: unknownReference) { input in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = addBundledDeclaration(ctx)
            try runSema(ctx)
            try checkUnknown(ctx)
        }
    }

    private var unknownReference: String {
        """
        package consumer
        import provider.flatMap
        fun missing(xs: List<Int>) = xs.flatMap(::notDeclared)
        """
    }

    private func checkUnknown(_ ctx: CompilationContext) throws {
        let ast = try #require(ctx.ast)
        let ref = try #require(ast.arena.exprs.enumerated().first { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let range = try #require(ast.arena.exprRange(ExprID(rawValue: Int32(ref.offset))))
        #expect(ctx.errorDiagnostics.contains { $0.primaryRange.map(range.contains) == true })
    }

    private func check(_ ctx: CompilationContext, compatible: Bool, bundled: FileID, imported: Bool) throws {
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("flatMap")
        }
        #expect(bindings.count == (compatible ? 6 : 4))
        for binding in bindings {
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            if compatible {
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["provider", "flatMap"])
                #expect(symbol.flags.contains(.importedLibrary) == imported)
            } else {
                #expect(sema.symbols.sourceFileID(for: symbol.id) == bundled)
                #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.intType])
            }
        }
    }
}
