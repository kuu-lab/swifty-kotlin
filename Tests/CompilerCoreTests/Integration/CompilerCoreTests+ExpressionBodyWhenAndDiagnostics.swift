#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension CompilerCoreTests {

    @Test func testCapturedSealedUpperBoundWhenIsExhaustive() throws {
        let source = """
        abstract class BaseSymbol<E : Declaration> {
            abstract val fir: E
        }
        abstract class CallableSymbol<D : CallableDeclaration> : BaseSymbol<D>()
        sealed class Declaration
        sealed class CallableDeclaration : Declaration()
        class FunctionDeclaration : CallableDeclaration()
        class VariableDeclaration : CallableDeclaration()

        val CallableSymbol<*>.isExtension: Boolean
            get() = when (fir) {
                is FunctionDeclaration -> true
                is VariableDeclaration -> false
            }

        val CallableSymbol<CallableDeclaration>.isExtensionWithFixedArgument: Boolean
            get() = when (fir) {
                is FunctionDeclaration -> true
                is VariableDeclaration -> false
            }
        """

        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)

            let diagnostics = diagnosticsForPath(paths[0], in: ctx)
            assertNoDiagnostic("KSWIFTK-SEMA-0004", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-0071", in: diagnostics)
        }
    }

    @Test func testExpressionBodyWhenAndDiagnosticsSema() throws {
        let sources: [String] = [
            // testSubjectLessWhenGuardChainSemaPassesWithElse
            """
            package sample0
                    fun classify(x: Int, y: Int): Int = when {
                        x > 0 -> 1
                        y > 0 -> 2
                        else -> 0
                    }

            """,

            // testSubjectLessWhenStatementWithoutElseIsNotFlaggedNonExhaustive
            //
            // A subject-less `when` used as a *statement* (its value discarded)
            // does not require exhaustiveness in Kotlin - only `when` used as an
            // expression does. Verified against real kotlinc: this snippet compiles
            // (with an "expression is unused" warning on the branch bodies, not an
            // exhaustiveness error).
            """
            package sample1
                    fun classify(x: Int): Int {
                        when {
                            x > 0 -> 1
                        }
                        return 0
                    }

            """,

            // testSubjectLessWhenWithNonBooleanConditionEmitsDiagnostic
            """
            package sample2
                    fun test() = when {
                        42 -> "invalid"
                        else -> "ok"
                    }

            """,

            // testUnresolvedIdentifierEmitsDiagnostic
            """
            package sample3
                    fun test() = unknownVariable

            """,

            // testUnresolvedFunctionCallEmitsDiagnostic
            """
            package sample4
                    fun test() = unknownFunction(1)

            """,

            // testUnresolvedTypeAnnotationEmitsDiagnostic
            """
            package sample5
                    fun test(x: UnknownType) = x

            """,

            // testSubjectLessWhenExpressionWithoutElseIsNonExhaustive
            //
            // Same branches as sample1, but the `when` is in expression position
            // (its value is returned) - exhaustiveness is still required here.
            """
            package sample6
                    fun classify(x: Int): Int {
                        return when {
                            x > 0 -> 1
                        }
                    }

            """
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            // testSubjectLessWhenGuardChainSemaPassesWithElse

            do {
                let sample0Path = paths[0]
                let sampleDiags = diagnosticsForPath(sample0Path, in: ctx)


                        assertNoDiagnostic("KSWIFTK-SEMA-0004", in: sampleDiags)

            }
            // testSubjectLessWhenStatementWithoutElseIsNotFlaggedNonExhaustive

            do {
                let sample1Path = paths[1]
                let sampleDiags = diagnosticsForPath(sample1Path, in: ctx)


                        assertNoDiagnostic("KSWIFTK-SEMA-0004", in: sampleDiags)

            }
            // testSubjectLessWhenWithNonBooleanConditionEmitsDiagnostic

            do {
                let sample2Path = paths[2]
                let sampleDiags = diagnosticsForPath(sample2Path, in: ctx)


                        assertHasDiagnostic("KSWIFTK-SEMA-0032", in: sampleDiags)

            }
            // testUnresolvedIdentifierEmitsDiagnostic

            do {
                let sample3Path = paths[3]
                let sampleDiags = diagnosticsForPath(sample3Path, in: ctx)


                        assertHasDiagnostic("KSWIFTK-SEMA-0022", in: sampleDiags)

            }
            // testUnresolvedFunctionCallEmitsDiagnostic

            do {
                let sample4Path = paths[4]
                let sampleDiags = diagnosticsForPath(sample4Path, in: ctx)


                        assertHasDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)

            }
            // testUnresolvedTypeAnnotationEmitsDiagnostic

            do {
                let sample5Path = paths[5]
                let sampleDiags = diagnosticsForPath(sample5Path, in: ctx)


                        assertHasDiagnostic("KSWIFTK-SEMA-0025", in: sampleDiags)

            }
            // testSubjectLessWhenExpressionWithoutElseIsNonExhaustive

            do {
                let sample6Path = paths[6]
                let sampleDiags = diagnosticsForPath(sample6Path, in: ctx)


                        assertHasDiagnostic("KSWIFTK-SEMA-0004", in: sampleDiags)

            }

        }
    }

    @Test func testDriverReportsPipelineOutputUnavailableWithoutICE() throws {
        let source = "fun main() = 0"
        let missingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("missing")
        let outputBase = missingDir.appendingPathComponent("result").path

        try withTemporaryFile(contents: source) { tempSourcePath in
            let options = makeTestOptions(
                moduleName: "PipelineFailure",
                inputs: [tempSourcePath],
                outputPath: outputBase,
                emit: .kirDump
            )
            let result = makeTestDriver().runForTesting(options: options)
            #expect(result.exitCode == 1)
            #expect(result.diagnostics.contains { $0.code == "KSWIFTK-PIPELINE-0003" })
            #expect(!(result.diagnostics.contains { $0.code == "KSWIFTK-ICE-0001" }))
        }
    }


    @Test func testFunctionExpressionBodyWhenRemainsExpressionBody() throws {
        let source = """
        fun classify(v: Int) = when (v) {
            0 -> 10
            else -> 20
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let file = try #require(ast.files.first)
        let declID = try #require(file.topLevelDecls.first)
        guard let decl = ast.arena.decl(declID), case let .funDecl(function) = decl else {
            Issue.record("Expected top-level function declaration.")
            return
        }

        switch function.body {
        case let .expr(exprID, _):
            guard let expr = ast.arena.expr(exprID),
                  case let .whenExpr(_, branches, elseExpr, _) = expr
            else {
                Issue.record("Expected expression body to be parsed as when expression.")
                return
            }
            #expect(branches.count == 1)
            #expect(elseExpr != nil)
        case .block, .unit:
            Issue.record("Expression-body function must not be parsed as block body.")
        }
    }


    @Test func testBlockBodySplitsStatementsOnNewline() throws {
        let source = """
        fun main() {
            println(1)
            println(2)
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let file = try #require(ast.files.first)
        let declID = try #require(file.topLevelDecls.first)
        guard let decl = ast.arena.decl(declID), case let .funDecl(function) = decl else {
            Issue.record("Expected top-level function declaration.")
            return
        }

        switch function.body {
        case let .block(exprIDs, _):
            #expect(exprIDs.count == 2)
            for exprID in exprIDs {
                guard let expr = ast.arena.expr(exprID), case .call = expr else {
                    Issue.record("Expected block statement to parse as call expression.")
                    return
                }
            }
        case .expr, .unit:
            Issue.record("Block-body function should produce block expressions.")
        }
    }


    @Test func testDoWhileInlineBodyParsesConditionOutsideBody() throws {
        let source = """
        fun main(): Int {
            var x = 0
            do x = x + 1 while (x < 3)
            return x
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let function = try #require(topLevelFunction(named: "main", in: ast, interner: ctx.interner))
        guard case let .block(stmts, _) = function.body else {
            Issue.record("Expected block-body function.")
            return
        }
        let doWhileExprID = try #require(stmts.first(where: { exprID in
            guard let expr = ast.arena.expr(exprID) else { return false }
            if case .doWhileExpr = expr { return true }
            return false
        }))

        guard let doWhileExpr = ast.arena.expr(doWhileExprID),
              case let .doWhileExpr(bodyExprID, conditionExprID, _, _) = doWhileExpr
        else {
            Issue.record("Expected do-while expression.")
            return
        }

        guard let bodyExpr = ast.arena.expr(bodyExprID),
              case let .localAssign(name, _, _) = bodyExpr
        else {
            Issue.record("Expected inline do-while body to parse as local assignment.")
            return
        }
        guard let declarationID = stmts.first,
              case let .localDecl(declaredName, _, _, _, _, _, _) = ast.arena.expr(declarationID)
        else {
            Issue.record("Expected the local declaration before the do-while loop.")
            return
        }
        #expect(name == declaredName)

        guard let conditionExpr = ast.arena.expr(conditionExprID),
              case let .binary(op, _, _, _) = conditionExpr
        else {
            Issue.record("Expected do-while condition to parse as binary expression.")
            return
        }
        #expect(op == .lessThan)

        if let bodyRange = ast.arena.exprRange(bodyExprID),
           let conditionRange = ast.arena.exprRange(conditionExprID)
        {
            #expect(bodyRange.end.offset <= conditionRange.start.offset)
        }
    }

    @Test func testLabeledDoWhileDoesNotConsumeFollowingLocalDeclaration() throws {
        let source = """
        fun main(): Int {
            var x = 0
            outer@ do {
                x += 1
                if (x == 2) break@outer
            } while (x < 5)

            var y = 0
            cont@ do {
                y += 1
                if (y < 3) continue@cont
            } while (y < 4)

            var z = 0
            do z = z + 1 while (z < 3)
            return x + y + z
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError)
    }


    @Test func testLambdaLiteralExpressionBodyParsesAsDedicatedExprNode() throws {
        let source = """
        fun build() = { x: Int -> x + 1 }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let function = try #require(topLevelFunction(named: "build", in: ast, interner: ctx.interner))
        guard case let .expr(exprID, _) = function.body,
              let expr = ast.arena.expr(exprID),
              case let .lambdaLiteral(params, bodyExprID, _, _) = expr
        else {
            Issue.record("Expected lambda literal expression body.")
            return
        }

        // Lambda body may be wrapped in blockExpr(statements: [], trailingExpr: expr)
        let effectiveBodyID: ExprID = if let bodyExpr = ast.arena.expr(bodyExprID),
                                         case let .blockExpr(_, trailing, _) = bodyExpr,
                                         let trailingID = trailing
        {
            trailingID
        } else {
            bodyExprID
        }
        guard let bodyExpr = ast.arena.expr(effectiveBodyID),
              case let .binary(_, lhs, _, _) = bodyExpr,
              case let .nameRef(parameterName, _) = ast.arena.expr(lhs)
        else {
            Issue.record("Expected parsed lambda body expression.")
            return
        }
        #expect(params == [parameterName])
    }


    @Test func testObjectLiteralExpressionBodyParsesAsDedicatedExprNode() throws {
        let source = """
        interface I
        fun build() = object : I {}
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let function = try #require(topLevelFunction(named: "build", in: ast, interner: ctx.interner))
        guard case let .expr(exprID, _) = function.body,
              let expr = ast.arena.expr(exprID),
              case let .objectLiteral(superTypes, _, _) = expr
        else {
            Issue.record("Expected object literal expression body.")
            return
        }

        #expect(superTypes.count == 1)
        let superType = try #require(ast.arena.typeRef(superTypes[0]))
        guard case let .named(path, _, _) = superType
        else {
            Issue.record("Expected named super type in object literal.")
            return
        }
        let interfaceDecl = try #require(firstInterfaceDecl(named: "I", in: ast, interner: ctx.interner))
        #expect(path == [interfaceDecl.name])
    }


    @Test func testCallableReferenceExpressionBodyParsesAsDedicatedExprNode() throws {
        let source = """
        fun target(x: Int) = x
        fun unbound() = ::target
        fun bound(x: Int) = x::toString
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let unbound = try #require(topLevelFunction(named: "unbound", in: ast, interner: ctx.interner))
        guard case let .expr(unboundExprID, _) = unbound.body,
              let unboundExpr = ast.arena.expr(unboundExprID),
              case let .callableRef(unboundReceiver, unboundMember, _) = unboundExpr
        else {
            Issue.record("Expected unbound callable reference.")
            return
        }
        #expect(unboundReceiver == nil)
        let target = try #require(topLevelFunction(named: "target", in: ast, interner: ctx.interner))
        #expect(unboundMember == target.name)

        let bound = try #require(topLevelFunction(named: "bound", in: ast, interner: ctx.interner))
        guard case let .expr(boundExprID, _) = bound.body,
              let boundExpr = ast.arena.expr(boundExprID),
              case let .callableRef(boundReceiver, boundMember, _) = boundExpr
        else {
            Issue.record("Expected bound callable reference.")
            return
        }
        #expect(boundMember == KnownCompilerNames(interner: ctx.interner).toString)
        let receiverExprID = try #require(boundReceiver)
        guard let receiverExpr = ast.arena.expr(receiverExprID),
              case let .nameRef(receiverName, _) = receiverExpr
        else {
            Issue.record("Expected callable reference receiver expression.")
            return
        }
        #expect(receiverName == bound.valueParams.first?.name)
    }


    @Test func testSubjectLessWhenParsesCorrectly() throws {
        let source = """
        fun classify(x: Int, y: Int): Int {
            return when {
                x > 0 -> 1
                y > 0 -> 2
                else -> 0
            }
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let file = try #require(ast.files.first)
        let declID = try #require(file.topLevelDecls.first)
        guard let decl = ast.arena.decl(declID), case let .funDecl(function) = decl else {
            Issue.record("Expected top-level function declaration.")
            return
        }

        switch function.body {
        case let .block(stmts, _):
            guard let returnExprID = stmts.first,
                  let returnExpr = ast.arena.expr(returnExprID),
                  case let .returnExpr(whenID, _, _) = returnExpr,
                  let whenID,
                  let whenExpr = ast.arena.expr(whenID),
                  case let .whenExpr(subject, branches, elseExpr, _) = whenExpr
            else {
                Issue.record("Expected return of when expression.")
                return
            }
            #expect(subject == nil, "Subject-less when must have nil subject.")
            #expect(branches.count == 2)
            #expect(elseExpr != nil)
        case .expr, .unit:
            Issue.record("Block-body function should produce block expressions.")
        }
    }

    /// KUU-4096: a compound when-branch condition list may span lines anywhere
    /// the grammar continues — after a comma (`is X,\nnull ->`), before a
    /// separator (`is A\n, is B ->`), around infix operators (`a\n&& b`,
    /// `a &&\nb`), before `is`/`!is`, and before postfix `.` (`x\n.plus(1)`).
    /// Previously the header scan rejected the break after `,`, so the entry
    /// was folded into the preceding branch body and its alternatives were
    /// lost, while a break before `.` made the CST layer splice a missing `->`
    /// into the token stream.
    @Test func testWhenBranchConditionsSpanningLinesAreExhaustive() throws {
        let source = """
        interface Subject<T> { val v: T? get() = null }
        interface Disposable

        private sealed class PublishState<T> {
            abstract val subject: Subject<T>

            class NotConnected<T>(override val subject: Subject<T>) : PublishState<T>()
            class Connected<T>(override val subject: Subject<T>, val disposables: Disposable) : PublishState<T>()
            class Disconnected<T>(override val subject: Subject<T>) : PublishState<T>()
        }

        class Box<T>(private val subjectFactory: () -> Subject<T>) {
            private fun PublishState<T>?.ensureConnected(): PublishState.Connected<T> =
                when (this) {
                    is PublishState.NotConnected -> PublishState.Connected(subject, object : Disposable {})
                    is PublishState.Connected -> this
                    is PublishState.Disconnected,
                    null -> {
                        val subject = subjectFactory()
                        PublishState.Connected(subject, object : Disposable {})
                    }
                }
        }
        """

        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)

            let diagnostics = diagnosticsForPath(paths[0], in: ctx)
            assertNoDiagnostic("KSWIFTK-SEMA-0071", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-0004", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-PARSE-0010", in: diagnostics)
        }
    }

    /// KUU-4096: newline-leading separators, infix operators, `is`/`!is`, and
    /// postfix `.` continue a when-branch condition instead of starting a new
    /// entry.
    @Test func testWhenBranchConditionsContinueAcrossLineBreaks() throws {
        let source = """
        fun Int.plus2(o: Int): Int = this + o
        fun k(x: Int): Int = when (x) {
            0 -> 1
            5
                .plus2(1) -> 6
            else -> 7
        }
        sealed class S {
            class A : S()
            class B : S()
            class C : S()
        }
        fun f(s: S?): Int = when (s) {
            is S.A
            ,
            is S.B -> 1
            is S.C,
            null -> 0
        }
        fun g(a: Boolean, b: Boolean, y: Any?): Int = when {
            a
            && b -> 1
            a &&
            b -> 2
            y
            is String -> 3
            y
            !is Int -> 4
            else -> 5
        }
        """

        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)

            let diagnostics = diagnosticsForPath(paths[0], in: ctx)
            assertNoDiagnostic("KSWIFTK-PARSE-0010", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-PARSE-0011", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-0071", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-0004", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-0002", in: diagnostics)
        }
    }

    /// KUU-4186: a newline-leading binary operator (`?:`, `&&`, comparisons,
    /// …) inside a when-branch body continues that body's expression — it can
    /// never open a new entry, so the body-end scan must not mistake it for a
    /// branch header just because a later `->` exists. Previously the scan
    /// accepted `?:` as a header candidate, truncated the body to its
    /// nullable prefix, and the resulting `when` type failed the declared
    /// return-type check (KSWIFTK-SEMA-0469), as in kotlinx-coroutines'
    /// `JobSupport.getCancellationException`.
    @Test func testWhenBranchBodyOperatorContinuationIsNotABranchHeader() throws {
        let source = """
        sealed class State {
            class Finishing(val rootCause: Int?) : State()
            class Done : State()
        }
        fun describe(state: State): Int =
            when (state) {
                is State.Finishing -> state.rootCause
                    ?: 0
                is State.Done -> 1
            }
        fun unwrap(state: State): Int =
            when (state) {
                is State.Finishing -> state.rootCause
                    ?.let { it + 1 }
                    ?: 0
                is State.Done -> 1
            }
        """

        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)

            let diagnostics = diagnosticsForPath(paths[0], in: ctx)
            assertNoDiagnostic("KSWIFTK-PARSE-0010", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-PARSE-0011", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-0469", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-0004", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-0071", in: diagnostics)
        }
    }

    /// KUU-4096: the multiline-continuation fix must not make genuinely
    /// non-exhaustive when expressions pass — a sealed branch that is only
    /// named inside a dropped/broken entry still has to be reported.
    @Test func testSealedWhenMultilineCompoundMissingBranchIsStillReported() throws {
        let source = """
        sealed class S {
            class A : S()
            class B : S()
            class C : S()
        }
        fun f(s: S?): Int = when (s) {
            is S.A,
            null -> 0
            is S.B -> 1
        }
        """

        let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-0071", atLeast: true)], includeStdlib: false)

        let diagnostics = diagnosticsForPath(ctx.inputPath(), in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0071", in: diagnostics)
    }

    /// A when-branch body that continues after a trailing binary operator must
    /// not be truncated when the RHS line is followed by another `is` branch:
    /// the scanner used to mistake the RHS for a new branch header because the
    /// next `is ... ->` made it reach an arrow.
    @Test func testWhenBranchBodyBinaryOperatorBeforeNextIsBranch() throws {
        let source = """
        open class Dialect
        class MysqlDialect : Dialect()
        class SqlServerDialect : Dialect()
        class PostgresDialect : Dialect()

        fun accepts(dialect: Dialect, unsigned: String, signed: String): Boolean =
            when (dialect) {
                is MysqlDialect -> unsigned.isNotEmpty() || signed.isNotEmpty()
                is SqlServerDialect -> unsigned.startsWith("byte") ||
                    signed.startsWith("short")
                is PostgresDialect -> signed.startsWith("short")
                else -> false
            }

        fun nullability(value: Any): String? =
            when (value) {
                is String -> value as String?
                is Int -> null
                else -> null
            }

        val step = 1
        class Box<T>

        fun stepBranch(value: Int): Int =
            when (value) {
                1 -> step
                -1 -> 2
                else -> 0
            }

        fun genericCastAssignment(value: Any): Any? {
            var out: Any? = null
            when (1) {
                1 -> out = value as Box<*>
                else -> out = null
            }
            return out
        }

        fun comparisonAfterParenthesizedCast(value: Any): Boolean =
            when (value) {
                is Int -> ((value as Int) < 0) || 10 >
                    0
                is String -> value.isNotEmpty()
                else -> false
            }
        """

        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)

            let diagnostics = diagnosticsForPath(paths[0], in: ctx)
            assertNoDiagnostic("KSWIFTK-PARSE-0001", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-PARSE-0010", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-0004", in: diagnostics)
        }
    }

}
#endif
