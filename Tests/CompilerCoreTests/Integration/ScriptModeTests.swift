#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ScriptModeTests {

    /// KUU-2786: kotlinc rejects top-level statements in a regular `.kt`
    /// ("expecting a top level declaration"); only `.kts` sources are scripts.
    private func compileDiagnostics(_ source: String, fileExtension: String) throws -> [Diagnostic] {
        var diagnostics: [Diagnostic] = []
        try withTemporaryFile(contents: source, fileExtension: fileExtension) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let options = makeTestOptions(
                moduleName: "TopLevelStatementKind",
                inputs: [path],
                outputPath: outputBase,
                emit: .kirDump
            )
            diagnostics = makeTestDriver().runForTesting(options: options).diagnostics
            try? FileManager.default.removeItem(atPath: outputBase + ".kir")
        }
        return diagnostics
    }

    @Test func testTopLevelStatementsAreRejectedInKtFile() throws {
        let source = """
        val results = mutableListOf<() -> Int>()
        var i = 0
        while (i < 10) {
            i++
        }
        println(i)
        """
        let diagnostics = try compileDiagnostics(source, fileExtension: "kt")
        let rejected = diagnostics.filter { $0.code == "KSWIFTK-PARSE-0025" }
        #expect(rejected.count == 2, "while and println are statements, the val/var are declarations: \(diagnostics)")
        #expect(rejected.allSatisfy { $0.severity == .error })
    }

    @Test func testTopLevelStatementsAreAcceptedInKtsFile() throws {
        let source = """
        var i = 0
        while (i < 3) {
            i++
        }
        println(i)
        """
        let diagnostics = try compileDiagnostics(source, fileExtension: "kts")
        #expect(!diagnostics.contains { $0.code == "KSWIFTK-PARSE-0025" })
        #expect(!diagnostics.contains { $0.severity == .error }, "\(diagnostics)")
    }

    @Test func testDeclarationsOnlyKtFileIsNotReportedAsScript() throws {
        let source = """
        val answer = 42
        fun main() {
            println(answer)
        }
        """
        let diagnostics = try compileDiagnostics(source, fileExtension: "kt")
        #expect(!diagnostics.contains { $0.code == "KSWIFTK-PARSE-0025" })
    }

    @Test func testScriptTopLevelStatementsCompileToKIR() throws {
        let source = """
        println("hello from script")
        val x = 1 + 2
        println(x)
        """
        try assertKotlinCompilesToKIR(source, moduleName: "ScriptTopLevelStmts", fileExtension: "kts")
    }

    @Test func testScriptFrontendPipeline() throws {
        let regular = """
        fun helper(x: Int): Int = x + 1
        class Config(val value: Int)
        """
        let script = """
        val greeting = "hello"
        var counter = 0
        counter = counter + 1
        println(greeting)
        println(counter)

        fun greet(name: String): String = "Hello, " + name
        println(greet("World"))

        val a = 3
        val b = 7
        val c = a + b
        println(c)
        a * b
        """

        try withTemporaryFiles(contents: [regular, script], fileExtension: "kts") { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runFrontend(ctx)

            for path in paths {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "Shared script fixture should have no errors for \(path): \(errors.map(\.message))")
            }

            let ast = try #require(ctx.ast)
            let scriptFile = try #require(ast.files.first(where: { !$0.scriptBody.isEmpty }))
            #expect(!ctx.diagnostics.hasError, "Combined script frontend fixture should compile without errors")
            #expect(scriptFile.scriptBody.count > 1, "scriptBody should contain multiple expressions")

            let topLevelDeclNames: [String] = scriptFile.topLevelDecls.compactMap { declID in
                guard let decl = ast.arena.decl(declID) else { return nil }
                if case let .funDecl(function) = decl {
                    return ctx.interner.resolve(function.name)
                }
                return nil
            }
            #expect(topLevelDeclNames.contains("main"), "BuildASTPhase must synthesise a 'main' entry for script content")
            #expect(
                topLevelDeclNames.filter { $0 == "greet" }.count == 1,
                "Top-level 'greet' must be registered exactly once, got: \(topLevelDeclNames)"
            )

            let localFunNamesInScriptBody: [String] = scriptFile.scriptBody.compactMap { exprID in
                guard let expr = ast.arena.expr(exprID),
                      case let .localFunDecl(name, _, _, _, _, _, _, _, _) = expr
                else {
                    return nil
                }
                return ctx.interner.resolve(name)
            }
            #expect(
                !localFunNamesInScriptBody.contains("greet"),
                "greet must not be duplicated as a local decl inside the synthesized main(), got: \(localFunNamesInScriptBody)"
            )

            #expect(ast.files.count >= 4, "Both user files + bundled stdlib must produce an ASTFile")
            let bundledFileCount = ast.files.count - 2
            let regularFile = ast.files.first(where: {
                $0.scriptBody.isEmpty && $0.fileID.rawValue >= Int32(bundledFileCount)
            })
            #expect(regularFile != nil, "One ASTFile must have an empty scriptBody")
        }
    }


    @Test func testScriptLevelFunctionDefinitionAlongsideStatements() throws {
        let source = """
        fun double(n: Int): Int = n * 2
        fun main() {
            println(double(21))
        }
        """
        try assertKotlinCompilesToKIR(source, moduleName: "ScriptHelperFun", fileExtension: "kts")
    }

    @Test func testParserRootKindIsScriptForExpressionStatements() throws {
        let source = """
        println("hello")
        1 + 2
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try LoadSourcesPhase().run(ctx)
            try LexPhase().run(ctx)
            try ParsePhase().run(ctx)

            let rootKinds = ctx.syntaxTrees.map { $0.1.node($0.2).kind }
            #expect(
                rootKinds.contains(.script),
                "A file with top-level expression statements must parse as .script, got: \(rootKinds)"
            )
        }
    }


    @Test func testScriptArithmeticExpressionCompilesToKIR() throws {
        let source = """
        val a = 3
        val b = 7
        a * b
        """
        try assertKotlinCompilesToKIR(source, moduleName: "ScriptArithLastExpr", fileExtension: "kts")
    }

    @Test func testScriptStringConcatenationCompilesToKIR() throws {
        let source = """
        println("hello" + " " + "world")
        val greeting = "hi"
        println(greeting + "!")
        """
        try assertKotlinCompilesToKIR(source, moduleName: "ScriptStringConcat", fileExtension: "kts")
    }

    @Test func testScriptMixedValAndExpressionStatementsCompileToKIR() throws {
        let source = """
        val x = 10
        println("start")
        val y = x * 2
        println(y)
        val z = x + y
        z
        """
        try assertKotlinCompilesToKIR(source, moduleName: "ScriptMixedValsAndExprs", fileExtension: "kts")
    }


    @Test func testParserRootKindIsScriptWhenFunDeclCoexistsWithStatement() throws {
        let source = """
        fun greet(name: String): String = "Hello, " + name
        println(greet("World"))
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try LoadSourcesPhase().run(ctx)
            try LexPhase().run(ctx)
            try ParsePhase().run(ctx)

            let rootKinds = ctx.syntaxTrees.map { $0.1.node($0.2).kind }
            #expect(
                rootKinds.contains(.script),
                "A file mixing a top-level fun decl with a top-level statement must parse as .script, got: \(rootKinds)"
            )
        }
    }


    @Test func testScriptTopLevelFunctionDeclarationAlongsideStatementCompilesToKIR() throws {
        let source = """
        fun greet(name: String): String {
            return "Hello, " + name
        }

        fun add(a: Int, b: Int): Int = a + b

        println(greet("World"))
        println(add(5, 3))
        """
        try assertKotlinCompilesToKIR(source, moduleName: "ScriptTopLevelFunAlongsideStatement", fileExtension: "kts")
    }

    @Test func testScriptRecursiveTopLevelFunctionCompilesToKIR() throws {
        let source = """
        fun factorial(n: Int): Int = if (n <= 1) 1 else n * factorial(n - 1)

        println(factorial(5))
        println(factorial(6))
        """
        try assertKotlinCompilesToKIR(source, moduleName: "ScriptRecursiveTopLevelFun", fileExtension: "kts")
    }

    @Test func testScriptTopLevelDataClassAndExtensionFunctionsCompileToKIR() throws {
        let source = """
        fun String.isPalindrome(): Boolean {
            return this == this.reversed()
        }

        data class Person(val name: String, val age: Int)

        fun Person.isAdult(): Boolean = age >= 18

        val text = "level"
        val person = Person("Alice", 25)

        println("'" + text + "' is palindrome: " + text.isPalindrome())
        println(person.name + " is adult: " + person.isAdult())
        """
        try assertKotlinCompilesToKIR(source, moduleName: "ScriptTopLevelDataClassAndExtension", fileExtension: "kts")
    }

    @Test func testScriptTopLevelGenericExtensionAndVarargFunctionsCompileToKIR() throws {
        let source = """
        fun<T> List<T>.firstMatching(predicate: (T) -> Boolean): T? {
            for (item in this) {
                if (predicate(item)) return item
            }
            return null
        }

        fun printAll(vararg items: Any) {
            items.forEach { println(it) }
        }

        fun calculate(base: Int, multiplier: Int = 2): Int = base * multiplier

        println(listOf(1, 2, 3).firstMatching { it > 2 })
        printAll("Hello", 42, true)
        println(calculate(10))
        println(calculate(10, 3))
        """
        try assertKotlinCompilesToKIR(source, moduleName: "ScriptTopLevelGenericExtensionAndVararg", fileExtension: "kts")
    }


}
#endif
