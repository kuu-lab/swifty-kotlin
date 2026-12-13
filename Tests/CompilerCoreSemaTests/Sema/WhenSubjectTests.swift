@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct WhenStatementContextTests {
    @Test func testCallAndIndexSubjectsInStatementPosition() throws {
        let source = """
        const val SUCCESS: Int = 1
        const val FAILURE: Int = 2
        class N { fun tryIt(): Int = SUCCESS }
        fun methodSubject(n: N) {
            while (true) {
                when (n.tryIt()) {
                    SUCCESS -> return
                    FAILURE -> return
                }
            }
        }
        fun number(): Int = 1
        fun callSubject() { when (number()) { 1 -> println(1) } }
        fun stringIndexSubject(query: String, index: Int) {
            when (query[index]) { '&' -> println(index) }
        }
        fun stringIndexInLoop(query: String) {
            for (index in 0 until query.length) {
                when (query[index]) { '&' -> continue }
                println(index)
            }
        }
        fun arrayIndexSubject(values: IntArray, index: Int) {
            when (values[index]) { 1 -> println(index) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testIssueReproductionAndLoopBodies() throws {
        let source = """
        private const val LF: Byte = 10
        fun byteSubjectWhen(b: Byte): Int {
            when (b) { LF -> return 1 }
            return 0
        }
        fun encodeToImpl(fromIndex: Int, toIndex: Int): Int {
            var start = fromIndex
            if (start >= toIndex) return 0
            while (true) {
                start += 1
                when { start >= toIndex -> break }
            }
            return start
        }
        fun doWhileBody(limit: Int): Int {
            var n = 0
            do {
                n += 1
                when { n >= limit -> break }
            } while (n < limit)
            return n
        }
        fun forBody(): Int {
            var sum = 0
            for (n in 1..3) {
                sum += n
                when (n) { 2 -> continue }
            }
            return sum
        }
        fun bareWhileBody(flag: Boolean) {
            while (flag) when { flag -> break }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sourceDiagnostics = diagnosticsForPath(ctx.options.inputs[0], in: ctx)
        #expect(!sourceDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0096" }, "Got: \(sourceDiagnostics)")
    }

    @Test func testDiscardedControlFlowBranchesAndUnitLambdaBodies() throws {
        let source = """
        fun runAction(action: () -> Unit) { action() }
        fun statements(flag: Boolean, n: Int) {
            if (flag) { when { n > 0 -> println(n) } }
            if (flag) {
                when (n) { 1 -> println(n) }
            } else {
                when { n > 0 -> println(n) }
            }
            when (n) {
                1 -> { when { flag -> println(n) } }
                else -> { when (n) { 2 -> println(n) } }
            }
            when {
                flag -> { when (n) { 1 -> println(n) } }
                else -> { when { n > 0 -> println(n) } }
            }
            try {
                when { flag -> println(n) }
            } catch (e: Exception) {
                when (n) { 1 -> println(n) }
            } finally {
                when { flag -> println(n) }
            }
            runAction { when { flag -> println(n) } }
            val action: () -> Unit = { when (n) { 1 -> println(n) } }
            action()
        }
        fun valueWithFinally(flag: Boolean): Int = try {
            1
        } finally {
            when { flag -> println(2) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testValueContextsStillRequireExhaustiveness() throws {
        let sources = [
            "fun number(): Int = 1\nfun test(): Int = when (number()) { 1 -> 1 }",
            "class N { fun tryIt(): Int = 1 }\nfun test(n: N) { val value = when (n.tryIt()) { 1 -> 1 } }",
            "fun test(query: String): Int = when (query[0]) { '&' -> 1 }",
            "fun test(values: IntArray): Int = when (values[0]) { 1 -> 1 }",
            "fun test(n: Byte): Int = when (n) { 1.toByte() -> 1 }",
            "fun test(flag: Boolean): Int { return when { flag -> 1 } }",
            "fun test(flag: Boolean) { val value = when { flag -> 1 } }",
            "fun take(n: Int) {}\nfun test(flag: Boolean) { take(when { flag -> 1 }) }",
            "fun test(flag: Boolean): Int = if (flag) { when { flag -> 1 } } else 0",
            "fun test(flag: Boolean): Int = try { when { flag -> 1 } } catch (e: Exception) { 0 }",
            "fun test(flag: Boolean): Int = try { 0 } catch (e: Exception) { when { flag -> 1 } }",
            "fun test(flag: Boolean): Int = when { flag -> when { flag -> 1 }; else -> 0 }",
            "fun test(flag: Boolean): Int = when (flag) { true -> 0; else -> when { flag -> 1 } }",
            "fun test(flag: Boolean): Unit = when { flag -> println(1) }",
        ]
        let packagedSources = sources.enumerated().map { "package value\($0.offset)\n\($0.element)" }
        try withTemporaryFiles(contents: packagedSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-0004" }.count == 1)
            }
        }
    }

    @Test func testClosedDomainStatementsStillRequireExhaustiveness() throws {
        let sources = [
            "fun test(flag: Boolean) { while (flag) { when (flag) { true -> break } } }",
            "fun test(flag: Boolean?) { if (true) { when (flag) { true -> println(1); false -> println(0) } } }",
            "enum class E { A, B }\nfun test(e: E) { try { when (e) { E.A -> println(1) } } finally {} }",
            "enum class E { A, B }\nfun test(e: E?) { when { true -> when (e) { E.A -> println(1); E.B -> println(2) } } }",
            "sealed interface S\nclass A : S\nclass B : S\nfun test(s: S) { if (true) { when (s) { is A -> println(1) } } }",
            "sealed interface S\nclass A : S\nfun test(s: S?) { val action: () -> Unit = { when (s) { is A -> println(1) } } }",
            "fun flag(): Boolean = true\nfun test() { when (flag()) { true -> println(1) } }",
            "fun test(flags: BooleanArray) { when (flags[0]) { true -> println(1) } }",
            "enum class E { A, B }\nfun entry(): E = E.A\nfun test() { when (entry()) { E.A -> println(1) } }",
            "sealed interface S\nclass A : S\nclass B : S\nfun subject(): S = A()\nfun test() { when (subject()) { is A -> println(1) } }",
        ]
        let packagedSources = sources.enumerated().map { "package closed\($0.offset)\n\($0.element)" }
        try withTemporaryFiles(contents: packagedSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for (index, path) in paths.enumerated() {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                let code = index == 4 || index == 9 ? "KSWIFTK-SEMA-0071" : "KSWIFTK-SEMA-0004"
                #expect(diagnostics.contains { $0.code == code })
            }
        }
    }
}

@Suite
struct WhenSubjectDeclarationTypeTests {
    @Test func nullableAnnotationControlsSubjectVariableType() throws {
        let ctx = try semaContext(from: """
        fun classify(): String = when (val missing: Int? = null) {
            null -> "literal"
            else -> missing.toString()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(ast.arena.snapshot().whenSubjectTypeRefs.keys.first)
        let symbol = try #require(sema.bindings.identifierSymbols[id])
        let type = try #require(sema.symbols.propertyType(for: symbol))
        #expect(sema.types.kind(of: type) == .primitive(.int, .nullable))
    }

    @Test(arguments: [
        "when (val value: Int = null) { else -> 1 }",
        "when (val value: Int? = \"wrong\") { else -> 1 }",
        "when (val value: String = 42) { else -> 1 }",
    ])
    func rejectsIncompatibleInitializers(_ expression: String) throws {
        let ctx = makeContextFromSource("fun classify(): Int = \(expression)", includeStdlib: true)
        try? runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(!errors.isEmpty)
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0468" })
    }

    @Test func exhaustivenessUsesDeclaredSubjectType() throws {
        let ctx = makeContextFromSource("""
        fun classify(): Int = when (val missing: Int? = null) {
            null -> 1
        }
        """, includeStdlib: true)
        try? runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0004" && $0.severity == .error
        })
    }

    @Test func annotationsProvideExpectedTypesAndBranchSmartCasts() throws {
        let ctx = try semaContext(from: """
        fun nullable(value: Int?): Int = when (val item: Int? = value) {
            null -> 0
            else -> item + 1
        }
        fun widened(): Long = when (val item: Long = 42) { else -> item }
        fun generic(): Int = when (val items: List<Int> = emptyList()) { else -> items.size }
        fun callable(): Int = when (val action: (Int) -> Int = { it + 1 }) {
            is (Int) -> Int -> action(2)
            else -> 0
        }
        fun checkedGeneric(): Int = when (val items: List<Int> = emptyList()) {
            is List<*> -> items.size
            else -> -1
        }
        fun membership(): Long = when (val item: Long = 42) {
            in 40L..45L -> item
            else -> 0L
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct WhenSubjectConditionTypeCompatibilityTests {
    @Test func rejectsDoubleLiteralForIntWhenSubject() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val x = 1
            when (x) {
                1.0 -> println("double")
                else -> println("else")
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0466", atLeast: true)], includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "Got: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0466")
        #expect(errors.first?.message.contains("Incompatible types in when branch condition") == true)
    }

    @Test func rejectsConditionsIncompatibleWithTheSubjectType() throws {
        let ctx = try semaContext(from: """
        fun main() {
            when (1) {
                1 -> println(1)
                true -> println(2)
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0466", atLeast: true)], includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "Got: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0466")
        #expect(errors.first?.message.contains("Incompatible types in when branch condition") == true)
    }

    @Test func preservesValidBooleanTypeAndMembershipConditions() throws {
        let ctx = try semaContext(from: """
        fun boolean(flag: Boolean): Int = when (flag) {
            true -> 1
            false -> 0
        }
        fun membership(value: Int): Int = when (value) {
            in 1..3 -> 1
            else -> 0
        }
        fun typeCheck(value: Any): Int = when (value) {
            is Int -> 1
            else -> 0
        }
        fun nullable(value: Int?): Int = when (value) {
            null -> 0
            1 -> 1
            else -> 2
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct SealedResultWhenJoinTests {
    private func context(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        // The executable fixtures cover the bundled stdlib separately.
        let input = "fun println(value: Any?) {}\n" + source
        _ = ctx.sourceManager.addFile(path: path, contents: Data(input.utf8))
        return ctx
    }

    @Test(arguments: ["sealed_result_nothing_when_map.kt", "sealed_result_nothing_when_map_branches.kt"])
    func whenJoinPreservesGenericResultArgument(fixture: String) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Tests/SharedFixtures/Kotlin/\(fixture)"), encoding: .utf8)
        let ctx = context(source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        let result = try #require(ctx.symbol("Result"))
        let expressions = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
            if case .whenExpr = expression { return true }
            return false
        }
        #expect(!expressions.isEmpty)
        for expression in expressions {
            let type = try #require(sema.bindings.exprType(for: expression))
            guard case let .classType(classType) = sema.types.kind(of: type),
                  classType.classSymbol == result,
                  classType.args.count == 1,
                  case let .invariant(argument) = classType.args[0],
                  case let .typeParam(parameter) = sema.types.kind(of: argument)
            else {
                Issue.record("Expected Result<R>, got \(sema.types.renderType(type))")
                continue
            }
            let symbol = try #require(sema.symbols.symbol(parameter.symbol))
            #expect(ctx.interner.resolve(symbol.name) == "R")
        }
    }

    @Test(arguments: ["invariant", "nullableNothing", "incompatibleSuccess"])
    func incompatibleResultBranchesRemainRejected(boundary: String) throws {
        let source: String
        switch boundary {
        case "invariant":
            source = """
            sealed interface Result<T> {
                data class Success<T>(val value: T) : Result<T>
                object Failure : Result<Nothing>
            }
            fun <T, R> Result<T>.map(f: (T) -> R): Result<R> = when (this) {
                Result.Failure -> Result.Failure
                is Result.Success -> Result.Success(f(value))
            }
            """
        case "nullableNothing":
            source = """
            sealed interface Result<out T> {
                data class Success<out T>(val value: T) : Result<T>
                object Failure : Result<Nothing?>
            }
            fun <T, R> Result<T>.map(f: (T) -> R): Result<R> = when (this) {
                Result.Failure -> Result.Failure
                is Result.Success -> Result.Success(f(value))
            }
            """
        default:
            source = """
            sealed interface Result<out T> {
                data class Success<out T>(val value: T) : Result<T>
                object Failure : Result<Nothing>
            }
            fun wrong(flag: Boolean): Result<Int> = when (flag) {
                true -> Result.Failure
                false -> Result.Success("wrong")
            }
            """
        }
        let ctx = context(source)
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }
}

@Suite
struct SealedHierarchyBoundaryTests {
    @Test(arguments: [
        ("same", 0),
        ("external", 5),
    ])
    func checksNestedAndCompanionSubclassesUsingActualPackage(packageName: String, expectedErrorCount: Int) {
        let basePath = "/tmp/sealed-base-\(UUID().uuidString).kt"
        let childPath = "/tmp/sealed-child-\(UUID().uuidString).kt"
        let options = CompilerOptions(moduleName: "Sealed", inputs: [basePath, childPath], outputPath: "/tmp/sealed",
                                      emit: .executable, target: defaultTargetTriple(), includeStdlib: false)
        let context = CompilerDriver().runFrontend(options: options, inMemorySources: [
            basePath: Data("package same\nsealed class Base".utf8),
            childPath: Data("""
            package \(packageName)
            import same.Base
            class Holder { class Nested: Base(); companion object { class CompanionNested: Base() } }
            interface Owner { class Nested: Base(); companion object { class CompanionNested: Base() } }
            object Singleton { class Nested: Base() }
            """.utf8),
        ]).context
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == expectedErrorCount, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0070" && $0.message.contains("same package") })
    }
}
