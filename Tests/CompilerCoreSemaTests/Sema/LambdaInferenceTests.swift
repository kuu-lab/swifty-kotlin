@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// KUU-2990: a lambda literal whose declared parameter count does not match the
/// expected function type must be rejected — `(Int, Int) -> Unit = { }` cannot
/// use an implicit `it`, and explicit parameters must match the arity exactly.
@Suite
struct LambdaArityMatchTests {

    private static let rejectSources: [String] = [
        // 0: implicit `it` against a two-parameter expected type
        """
        package reject0

        val f: (Int, Int) -> Unit = { }
        """,
        // 1: one declared parameter against a two-parameter expected type
        """
        package reject1

        val g: (Int, Int) -> Unit = { a -> println(a) }
        """,
        // 2: two declared parameters against a one-parameter expected type
        """
        package reject2

        val h: (Int) -> Unit = { a, b -> println(a) }
        """,
        // 3: one declared parameter against a zero-parameter expected type
        """
        package reject3

        val i: () -> Unit = { a -> println(a) }
        """,
        // 4: SAM conversion with a two-parameter abstract method
        """
        package reject4

        fun interface Cmp { fun compare(a: Int, b: Int): Int }

        val c = Cmp { }
        """,
        // 5: suspend function type still enforces arity
        """
        package reject5

        val s: suspend (Int, Int) -> Unit = { }
        """,
        // 6: extension function type with two value parameters
        """
        package reject6

        val e: Int.(String, String) -> Unit = { }
        """,
        // 7: trailing lambda against a two-parameter HOF argument
        """
        package reject7

        fun consume(f: (Int, Int) -> Unit) = f(1, 2)

        fun main() {
            consume { }
        }
        """,
        // 8: nullable function type keeps the arity contract
        """
        package reject8

        val n: ((Int, Int) -> Unit)? = { }
        """,
    ]

    private static let acceptSources: [String] = [
        // 0: implicit `it` for a single-parameter expected type
        """
        package accept0

        val f: (Int) -> Unit = { }
        """,
        // 1: zero-parameter lambda against a zero-parameter expected type,
        //    plus an uncontextualized lambda with no expected type at all
        """
        package accept1

        val f: () -> Unit = { }
        val g = { }
        """,
        // 2: matching two-parameter lambda
        """
        package accept2

        val f: (Int, Int) -> Unit = { a, b -> println(a + b) }
        """,
        // 3: extension receiver does not count toward `it` arity
        """
        package accept3

        val e: Int.(String) -> Unit = { println(it.length + this) }
        """,
        // 4: SAM conversion with matching arity
        """
        package accept4

        fun interface Cmp { fun compare(a: Int, b: Int): Int }

        fun main() {
            val c = Cmp { a, b -> a - b }
            println(c.compare(3, 1))
        }
        """,
        // 5: directly-invoked annotated lambda — the synthetic `() -> Any`
        //    expected type carries no arity contract (`{ x: Int -> }(4)` is
        //    accepted by kotlinc)
        """
        package accept5

        fun main() {
            { x: Int -> println(x) }(4)
        }
        """,
        // 6: matching trailing lambda arity
        """
        package accept6

        fun consume(f: (Int, Int) -> Unit) = f(1, 2)

        fun main() {
            consume { a, b -> println(a + b) }
        }
        """,
        // 7: destructured parameter still counts as one declared parameter
        """
        package accept7

        fun main() {
            println(listOf(2 to 3).fold(0) { acc, (first, second) -> acc + first * second })
        }
        """,
    ]

    private static nonisolated(unsafe) var _rejectShared: (ctx: CompilationContext, paths: [String])?
    private static nonisolated(unsafe) var _acceptShared: (ctx: CompilationContext, paths: [String])?

    private func rejectShared() throws -> (ctx: CompilationContext, paths: [String]) {
        if let cached = Self._rejectShared { return cached }
        var result: (ctx: CompilationContext, paths: [String])?
        try withTemporaryFiles(contents: Self.rejectSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            result = (ctx, paths)
        }
        let pair = try #require(result)
        Self._rejectShared = pair
        return pair
    }

    private func acceptShared() throws -> (ctx: CompilationContext, paths: [String]) {
        if let cached = Self._acceptShared { return cached }
        var result: (ctx: CompilationContext, paths: [String])?
        try withTemporaryFiles(contents: Self.acceptSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            result = (ctx, paths)
        }
        let pair = try #require(result)
        Self._acceptShared = pair
        return pair
    }

    private func expectArityMismatch(index: Int, sourceLocation: String) async throws {
        let (ctx, paths) = try rejectShared()
        let mismatches = diagnosticsForPath(paths[index], in: ctx).filter {
            $0.code == "KSWIFTK-SEMA-0433"
        }
        #expect(
            !mismatches.isEmpty,
            "\(sourceLocation): expected KSWIFTK-SEMA-0433, got: \(diagnosticsForPath(paths[index], in: ctx))"
        )
    }

    @Test
    func implicitItAgainstTwoParametersIsRejected() async throws {
        try await expectArityMismatch(index: 0, sourceLocation: "val f: (Int, Int) -> Unit = { }")
    }

    @Test
    func oneDeclaredParameterAgainstTwoExpectedIsRejected() async throws {
        try await expectArityMismatch(index: 1, sourceLocation: "{ a -> } vs (Int, Int) -> Unit")
    }

    @Test
    func twoDeclaredParametersAgainstOneExpectedIsRejected() async throws {
        try await expectArityMismatch(index: 2, sourceLocation: "{ a, b -> } vs (Int) -> Unit")
    }

    @Test
    func oneDeclaredParameterAgainstZeroExpectedIsRejected() async throws {
        try await expectArityMismatch(index: 3, sourceLocation: "{ a -> } vs () -> Unit")
    }

    @Test
    func samLambdaWithMissingParametersIsRejected() async throws {
        try await expectArityMismatch(index: 4, sourceLocation: "Cmp { }")
    }

    @Test
    func suspendFunctionTypeArityMismatchIsRejected() async throws {
        try await expectArityMismatch(index: 5, sourceLocation: "suspend (Int, Int) -> Unit = { }")
    }

    @Test
    func extensionFunctionTypeArityMismatchIsRejected() async throws {
        try await expectArityMismatch(index: 6, sourceLocation: "Int.(String, String) -> Unit = { }")
    }

    @Test
    func trailingLambdaArityMismatchIsRejected() async throws {
        let (ctx, paths) = try rejectShared()
        let diagnostics = diagnosticsForPath(paths[7], in: ctx)
        #expect(
            diagnostics.contains { $0.severity == .error },
            "`consume { }` with a (Int, Int) -> Unit parameter must be an error, got: \(diagnostics)"
        )
    }

    @Test
    func nullableFunctionTypeArityMismatchIsRejected() async throws {
        try await expectArityMismatch(index: 8, sourceLocation: "((Int, Int) -> Unit)? = { }")
    }

    private func expectClean(index: Int, sourceLocation: String) async throws {
        let (ctx, paths) = try acceptShared()
        let errors = diagnosticsForPath(paths[index], in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(sourceLocation): \(errors)")
    }

    @Test
    func implicitItForSingleParameterIsAccepted() async throws {
        try await expectClean(index: 0, sourceLocation: "val f: (Int) -> Unit = { }")
    }

    @Test
    func zeroParameterAndUncontextualizedLambdasAreAccepted() async throws {
        try await expectClean(index: 1, sourceLocation: "val f: () -> Unit = { }")
    }

    @Test
    func matchingTwoParameterLambdaIsAccepted() async throws {
        try await expectClean(index: 2, sourceLocation: "{ a, b -> } vs (Int, Int) -> Unit")
    }

    @Test
    func extensionReceiverKeepsImplicitIt() async throws {
        try await expectClean(index: 3, sourceLocation: "Int.(String) -> Unit = { }")
    }

    @Test
    func samLambdaWithMatchingArityIsAccepted() async throws {
        try await expectClean(index: 4, sourceLocation: "Cmp { a, b -> }")
    }

    @Test
    func directlyInvokedAnnotatedLambdaIsAccepted() async throws {
        try await expectClean(index: 5, sourceLocation: "{ x: Int -> }(4)")
    }

    @Test
    func matchingTrailingLambdaIsAccepted() async throws {
        try await expectClean(index: 6, sourceLocation: "consume { a, b -> }")
    }

    @Test
    func destructuredParameterCountsAsOne() async throws {
        try await expectClean(index: 7, sourceLocation: "fold { acc, (a, b) -> }")
    }
}

@Suite
struct LambdaDestructuringInferenceTests {
    @Test
    func singleComponentBindsExpectedType() throws {
        let sources = [
            """
            package singleList
            fun main() {
                val transform: (List<Int>) -> Int = { (a) -> a }
                println(transform(listOf(7, 8)))
            }
            """,
            """
            package singleCustom
            class Box(val value: Int) { operator fun component1(): Int = value }
            fun main() {
                val transform: (Box) -> Int = { (a) -> a }
                println(transform(Box(7)))
            }
            """,
            """
            package singleIgnored
            fun main() {
                val transform: (List<Int>) -> Int = { (_) -> 7 }
                println(transform(listOf(7, 8)))
            }
            """,
            """
            package singleMixed
            fun main() {
                val transform: (Int, List<Int>) -> Int = { acc, (a) -> acc + a }
                val reverse: (List<Int>, Int) -> Int = { (a), acc -> a + acc }
                println(transform(1, listOf(7)))
                println(reverse(listOf(7), 1))
            }
            """,
            """
            package singleAnnotated
            fun main() {
                val transform = { (a): List<Int> -> a }
                val mixed = { acc: Int, (a): List<Int> -> acc + a }
                println(transform(listOf(7)))
                println(mixed(1, listOf(7)))
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            for (index, path) in paths.enumerated() {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "\(sources[index]): \(errors)")
                if index == 2 { continue }
                let refs = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
                    guard case let .nameRef(name, _) = expression else { return false }
                    return ctx.interner.resolve(name) == "a"
                }
                let types = refs.compactMap { sema.bindings.exprType(for: $0) }
                #expect(!types.isEmpty)
                #expect(types.allSatisfy { $0 == sema.types.intType })
            }
        }
    }

    @Test
    func suspendLambdaSquareBracketDestructuringBindsComponents() throws {
        let source = """
        data class A(val o: String) {
            operator fun component2(): String = "K"
        }
        fun builder(c: suspend (A) -> Unit) {}
        fun run(): String {
            var result = ""
            builder { [x, y] -> result = x + y }
            return result
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .nameRef(name, _) = expression else { return false }
            return ["x", "y"].contains(ctx.interner.resolve(name))
        }
        var checked: Set<String> = []
        for id in references {
            guard case let .nameRef(name, _)? = ast.arena.expr(id),
                  let type = sema.bindings.exprType(for: id)
            else { continue }
            let nameText = ctx.interner.resolve(name)
            #expect(type == sema.types.stringType)
            checked.insert(nameText)
        }
        #expect(checked == ["x", "y"])
    }

    @Test
    func runningFoldBindsSecondParameterComponents() throws {
        let source = """
        data class Point(val x:Int){operator fun plus(p:Point)=Point(x+p.x);operator fun times(n:Int)=Point(x*n)}
        fun main(){println(listOf(Point(2) to 3).runningFold(Point(0)){acc,(direction,distance)->acc+direction*distance}.last().x)}
        """
        let ctx = try semaContext(from: [source], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let point = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("Point")]).first {
            sema.symbols.symbol($0)?.kind == .class
        })
        var checked: Set<String> = []
        let references = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .nameRef(name, _) = expression else { return false }
            return ["direction", "distance"].contains(ctx.interner.resolve(name))
        }
        for id in references {
            guard case let .nameRef(name, _)? = ast.arena.expr(id) else { continue }
            let text = ctx.interner.resolve(name)
            guard text == "direction" || text == "distance" else { continue }
            // Speculative parsing can leave unbound expressions in the arena.
            guard let type = sema.bindings.exprType(for: id) else { continue }
            if text == "distance" {
                #expect(type == sema.types.intType)
            } else {
                guard case let .classType(classType) = sema.types.kind(of: type) else {
                    Issue.record("direction must have type Point")
                    continue
                }
                #expect(classType.classSymbol == point)
            }
            checked.insert(text)
        }
        #expect(checked == ["direction", "distance"])
    }

    @Test
    func completeNameBasedDestructuringBindsLambdaParameterProperties() throws {
        let source = """
        class Point(val first: Int, val second: Int)
        fun transform(point: Point): Int {
            val combine: (Point) -> Int = { (first, second) -> first + second }
            return combine(point)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                frontendFlags: ["name-based-destructuring=complete"],
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)
            let sourceDiagnostics = diagnosticsForPath(path, in: ctx)
            #expect(!sourceDiagnostics.hasError, "Unexpected diagnostics: \(sourceDiagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let declarationIndex = try #require(ast.arena.exprs.indices.first { index in
                if case .destructuringDecl = ast.arena.exprs[index] { return true }
                return false
            })
            let declarationID = ExprID(rawValue: Int32(declarationIndex))
            #expect(sema.bindings.destructuringProperty(for: declarationID, index: 0) != nil)
            #expect(sema.bindings.destructuringProperty(for: declarationID, index: 1) != nil)
        }
    }

    @Test
    func acceptsMixedDestructuring() throws {
        let expressions = [
            "listOf(2 to 3).runningFold(0) { acc, (_, value) -> acc + value }",
            "listOf(2 to 3).runningFold(0) { acc, (value, _) -> acc + value }",
            "listOf(2 to 3).runningFold(0) { acc, (_, _) -> acc + 1 }",
            "listOf(2 to 3).fold(0) { acc, (first, second) -> acc + first * second }",
            "listOf(2 to 3).foldRight(0) { (first, second), acc -> acc + first * second }",
            "listOf(2 to 3).forEachIndexed { index, (first, second) -> println(index + first * second) }",
            "listOf(2 to 3).zip(listOf(4 to 5)) { (a, b), (c, d) -> a * b + c * d }",
            "listOf(2 to 3).fold(0) { acc: Int, (first, second): Pair<Int, Int> -> acc + first * second }",
            "listOf(2 to 3).fold(0) { __destructured_1, (first, second) -> __destructured_1 + first + second }",
            "listOf(2 to 3).zip(listOf(4 to 5)) { (__destructured_1, b), (c, d) -> __destructured_1 + b + c + d }",
        ]
        let sources = expressions.enumerated().map { index, expression in
            "package sample\(index)\nfun main() { println(\(expression)) }"
        }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for (index, path) in paths.enumerated() {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "\(expressions[index]): \(errors)")
            }
        }
    }

    @Test
    func rejectsInvalidComponents() throws {
        let cases = [
            ("listOf(2).forEach { (first) -> println(first) }", ["KSWIFTK-SEMA-0086"]),
            ("listOf(listOf(2)).forEach { (first): List<String> -> println(first) }", ["KSWIFTK-SEMA-0025"]),
            ("listOf(2 to 3).fold(0) { acc, (first, second, third) -> acc + third }", ["KSWIFTK-SEMA-0086"]),
            ("listOf(2).fold(0) { acc, (first, second) -> acc + first }", ["KSWIFTK-SEMA-0086"]),
            ("listOf(2 to 3).fold(0) { acc, (first, _) -> acc + second }", ["KSWIFTK-SEMA-0022"]),
            ("listOf(2 to 3).fold(0) { acc, (first, second): Pair<String, Int> -> acc + first.length + second }", ["KSWIFTK-SEMA-0025", "KSWIFTK-SEMA-0002"]),
        ]
        let sources = cases.enumerated().map { index, testCase in
            "package sample\(index)\nfun main() { println(\(testCase.0)) }"
        }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for (index, path) in paths.enumerated() {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.contains { cases[index].1.contains($0.code) }, "\(cases[index].0): \(errors)")
            }
        }
    }
}
