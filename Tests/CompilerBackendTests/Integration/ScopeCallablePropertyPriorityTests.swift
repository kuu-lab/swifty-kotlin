import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct ScopeCallablePropertyPriorityTests {
    private let expected = "16\ngetters:1\n11\n4\n16\n5\n99\n6\n7\n8\n18\n10\nnull\ngetters:1\n13\ngetters:2\n17\n6\n"
    private var repository: URL {
        backendIntegrationRepositoryRoot(from: #filePath)
    }
    private func fixture() throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/scope_callable_property_priority.kt"), encoding: .utf8)
    }




    @Test
    func importedLibraryPriorityMatchesJVM() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        let source = try fixture()
        let main = try #require(source.range(of: "fun main() {"))
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("Api").path
        try ("package callbacks\n" + source[..<main.lowerBound]).write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ScopeAPI", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("import callbacks.*\n" + source[main.lowerBound...]).write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ScopeConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expected)
    }

    @Test(arguments: ["explicit", "alias", "wildcard", "explicitFunction", "aliasFunction", "sameTierFunction", "missing"])
    func importTiersStayDistinct(_ mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("Api").path
        try """
        package callbacks
        class Holder(val seed: Int)
        val Holder.apply: ((Int) -> Int) -> Int get() = { transform -> transform(seed) }
        """.write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ImportsAPI", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        )))
        let imports: String = switch mode {
        case "explicit": "import callbacks.Holder\nimport callbacks.apply\n"
        case "alias": "import callbacks.Holder\nimport callbacks.apply as operation\n"
        case "wildcard": "import callbacks.*\n"
        case "explicitFunction": "import callbacks.*\nimport kotlin.apply\n"
        case "aliasFunction": "import callbacks.*\nimport kotlin.also as apply\n"
        case "sameTierFunction": "import callbacks.Holder\nimport callbacks.apply\nimport kotlin.apply\n"
        default: "import callbacks.Holder\n"
        }
        let call: String
        let expectedOutput: String
        if mode == "aliasFunction" {
            call = "println(Holder(8).apply { println(it.seed) }.seed)"
            expectedOutput = "8\n8\n"
        } else {
            let name = mode == "alias" ? "operation" : "apply"
            call = "println(Holder(8).\(name) { it * 2 })"
            expectedOutput = "16\n"
        }
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try (imports + "fun main() { \(call) }").write(toFile: input, atomically: true, encoding: .utf8)
        let result = makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ImportsConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        ))
        if ["explicitFunction", "sameTierFunction", "missing"].contains(mode) {
            #expect(result.exitCode != 0)
            #expect(result.diagnostics.contains { $0.severity == .error && $0.message.contains("it") })
        } else {
            try assertCompilationSucceeded(result)
            let execution = try CommandRunner.run(executable: output, arguments: [])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == expectedOutput)
        }
    }

    @Test(arguments: ["explicit", "alias", "explicitFoo", "aliasFoo"])
    func explicitGetterPrecedesSamePackageGetter(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let model = directory.appendingPathComponent("model.kt").path
        let other = directory.appendingPathComponent("other.kt").path
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        let library = directory.appendingPathComponent("Api").path
        let callee = mode.hasSuffix("Foo") ? "foo" : "apply"
        let importedName = mode.hasPrefix("alias") ? "operation" : callee
        let alias = mode.hasPrefix("alias") ? " as \(callee)" : ""
        try "package model\nclass Holder(val seed: Int)".write(toFile: model, atomically: true, encoding: .utf8)
        try """
        package other
        import model.Holder
        val Holder.\(importedName): (Holder.() -> Unit) -> Int get() = { 1 }
        """.write(toFile: other, atomically: true, encoding: .utf8)
        try """
        package current
        import model.Holder
        import other.\(importedName)\(alias)
        val Holder.\(callee): (Holder.() -> Unit) -> Int get() = { 2 }
        fun main() { println(Holder(8).\(callee) { }) }
        """.write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "PriorityAPI", inputs: [model, other], outputPath: library, emit: .library,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        )))
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "PriorityConsumer", inputs: [input],
            outputPath: output, emit: .executable, searchPaths: [library + ".kklib"],
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "1\n")
    }



    @Test(arguments: [false, true], ["alias", "chain", "renamed", "concrete", "shadow", "label", "primitiveSpelling", "builtin", "qualified", "qualifiedChain", "qualifiedConcrete", "qualifiedShadow", "qualifiedImplicitShadow", "qualifiedClassLiteral", "qualifiedPrivate"])
    func ordinaryZeroArgumentAliasReferences(imported: Bool, mode: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("AliasModel.kklib")
        let declarations = """
            package model
            open class V
            class B<T> : V()
            typealias BV = B<Int>
            typealias Chain = BV
            private typealias Hidden = BV
            class P<T : V>(val x: T)
            val <T : V> T.item: P<T> get() = P(this)
            val V.label: Int get() = 42
            class Other(val item: Int)
            class Holder(val BV: Other)
            """
        func addDeclarations(_ ctx: CompilationContext) {
            _ = ctx.sourceManager.addFile(path: "__bundled_model/Model.kt", contents: Data(declarations.utf8), origin: .bundledStdlib)
        }
        if imported {
            let ctx = makeCompilationContext(inputs: [], moduleName: "AliasModel", emit: .library, outputPath: artifact.path,
                includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            addDeclarations(ctx)
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try CodegenPhase().run(ctx)
        }
        let path = "/virtual/alias-reference.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { addDeclarations(ctx) }
        let declaration = switch mode {
        case "alias": "fun ref(): (BV) -> P<BV> = BV::item"
        case "chain": "fun ref(): (Chain) -> P<Chain> = Chain::item"
        case "renamed": "fun ref(): (Imported) -> P<Imported> = Imported::item"
        case "concrete": "fun ref(): (B<Int>) -> P<B<Int>> = B<Int>::item"
        case "shadow": "fun ref(BV: Other): () -> Int = BV::item"
        case "primitiveSpelling": """
            typealias Int = B<kotlin.Int>
            val <T : V> T.plus: P<T> get() = P(this)
            fun ref(): (Int) -> P<Int> = Int::plus
            """
        case "builtin": "fun ref(): (Int, Int) -> Int = Int::plus"
        case "qualified": "fun ref(): (BV) -> P<BV> = model.BV::item"
        case "qualifiedChain": "fun ref(): (Chain) -> P<Chain> = model.Chain::item"
        case "qualifiedConcrete": "fun ref(): (Other) -> Int = model.Other::item"
        case "qualifiedShadow": "fun ref(model: Holder): () -> Int = model.BV::item"
        case "qualifiedImplicitShadow": "class Consumer(val model: Holder) { fun ref(): () -> Int = model.BV::item }"
        case "qualifiedClassLiteral": "fun ref() = model.Other::class"
        case "qualifiedPrivate": "fun ref(): (BV) -> P<BV> = model.Hidden::item"
        default: "fun ref(): (BV) -> Int = BV::label"
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            package app
            import model.*
            import model.BV
            import model.BV as Imported
            \(declaration)
            """.utf8))
        try runSema(ctx)
        if mode == "qualifiedPrivate" {
            #expect(ctx.diagnostics.hasError)
            if !imported {
                #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0040" })
            }
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expression = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        })
        if mode == "qualifiedClassLiteral" {
            let resolved = try #require(sema.bindings.classRefTargetType(for: expression))
            guard case let .classType(type) = sema.types.kind(of: resolved) else {
                Issue.record("Expected concrete class-literal target")
                return
            }
            #expect(type.classSymbol == ctx.symbol("model.Other"))
            return
        }
        if mode == "builtin" {
            #expect(sema.bindings.primitiveOperatorCallableRef(for: expression) == .add)
            return
        }
        let fqName = switch mode {
        case "shadow", "qualifiedConcrete", "qualifiedShadow", "qualifiedImplicitShadow": "model.Other.item"
        case "label": "model.label"
        case "primitiveSpelling": "app.plus"
        default: "model.item"
        }
        let property = try #require(ctx.symbol(fqName))
        #expect(sema.bindings.identifierSymbol(for: expression) == property)
        if ["qualifiedConcrete", "qualifiedShadow", "qualifiedImplicitShadow"].contains(mode) {
            #expect(sema.bindings.isUnboundCallableRef(expression) == (mode == "qualifiedConcrete"))
            return
        }
        if mode != "shadow" && mode != "label" {
            let binding = try #require(sema.bindings.callableReferenceBinding(for: expression))
            #expect(binding.chosenCallee == sema.symbols.extensionPropertyGetterAccessor(for: property))
            guard case let .callableRef(receiver?, _, _) = ast.arena.expr(expression) else {
                Issue.record("Expected an explicit classifier receiver")
                return
            }
            let resolved = try #require(sema.bindings.exprType(for: receiver))
            #expect(binding.substitutedTypeArguments == [resolved])
            guard case let .classType(type) = sema.types.kind(of: resolved) else {
                Issue.record("Expected specialized B<Int>")
                return
            }
            #expect(type.classSymbol == ctx.symbol("model.B"))
            #expect(type.args == [.invariant(sema.types.intType)])
        }
    }

}
