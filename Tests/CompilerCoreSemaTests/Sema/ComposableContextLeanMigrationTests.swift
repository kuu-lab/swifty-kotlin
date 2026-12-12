#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ComposableContextLeanMigrationTests {
    private let composeRuntimeStubs = """
    package androidx.compose.runtime

    annotation class Composable
    annotation class ReadOnlyComposable
    annotation class DisallowComposableCalls
    """

    @Test
    func typedBridgeEvaluatesFunctionLambdaAndSuppressionTransitions() {
        let inlineLambda = LeanParser.composableLambdaFacts(
            isDisallowed: false,
            isComposable: false,
            isInlineLambda: true,
            isInlineAnonymousFunction: false
        )
        let inlineAnonymous = LeanParser.composableLambdaFacts(
            isDisallowed: false,
            isComposable: false,
            isInlineLambda: false,
            isInlineAnonymousFunction: true
        )
        let composableLambda = LeanParser.composableLambdaFacts(
            isDisallowed: false,
            isComposable: true,
            isInlineLambda: false,
            isInlineAnonymousFunction: false
        )
        let disallowedComposableLambda = LeanParser.composableLambdaFacts(
            isDisallowed: true,
            isComposable: true,
            isInlineLambda: false,
            isInlineAnonymousFunction: false
        )

        let empty = LeanParser.composableContextStatus(
            lambdaFacts: [], hasFunction: false, isComposable: false, isReadOnly: false, isSuppressed: false
        )
        #expect(empty?.allowed == false)
        #expect(empty?.isReadOnly == false)

        let readOnlyFunction = LeanParser.composableContextStatus(
            lambdaFacts: [], hasFunction: true, isComposable: true, isReadOnly: true, isSuppressed: false
        )
        #expect(readOnlyFunction?.allowed == true)
        #expect(readOnlyFunction?.isReadOnly == true)

        let suppressedFunction = LeanParser.composableContextStatus(
            lambdaFacts: [], hasFunction: true, isComposable: false, isReadOnly: false, isSuppressed: true
        )
        #expect(suppressedFunction?.allowed == true)
        #expect(suppressedFunction?.isReadOnly == false)

        let composableArgument = LeanParser.composableContextStatus(
            lambdaFacts: [composableLambda], hasFunction: false, isComposable: false, isReadOnly: false, isSuppressed: false
        )
        #expect(composableArgument?.allowed == true)
        #expect(composableArgument?.isReadOnly == false)

        let resettingLambda = LeanParser.composableContextStatus(
            lambdaFacts: [0], hasFunction: true, isComposable: true, isReadOnly: true, isSuppressed: false
        )
        #expect(resettingLambda?.allowed == false)
        #expect(resettingLambda?.isReadOnly == false)

        let transparentInlineLambda = LeanParser.composableContextStatus(
            lambdaFacts: [inlineLambda], hasFunction: true, isComposable: true, isReadOnly: true, isSuppressed: false
        )
        #expect(transparentInlineLambda?.allowed == true)
        #expect(transparentInlineLambda?.isReadOnly == true)

        let transparentInlineAnonymous = LeanParser.composableContextStatus(
            lambdaFacts: [inlineAnonymous], hasFunction: true, isComposable: true, isReadOnly: false, isSuppressed: false
        )
        #expect(transparentInlineAnonymous?.allowed == true)
        #expect(transparentInlineAnonymous?.isReadOnly == false)

        let disallowedWinsOverComposable = LeanParser.composableContextStatus(
            lambdaFacts: [disallowedComposableLambda], hasFunction: true, isComposable: true, isReadOnly: true, isSuppressed: false
        )
        #expect(disallowedWinsOverComposable?.allowed == false)
        #expect(disallowedWinsOverComposable?.isReadOnly == false)
    }

    @Test
    func composableValidationDiagnosticsKeepCallExpressionRanges() throws {
        let userSource = """
        package com.example

        import androidx.compose.runtime.Composable
        import androidx.compose.runtime.DisallowComposableCalls
        import androidx.compose.runtime.ReadOnlyComposable

        @Composable
        fun Greeting() {}

        fun nonComposableCaller() {
            Greeting() // nonComposableCall
        }

        @Composable
        @ReadOnlyComposable
        fun readOnlyCaller() {
            Greeting() // readOnlyCall
        }

        @Composable
        inline fun nonComposableSlot(block: @DisallowComposableCalls () -> Unit) {
            block()
        }

        @Composable
        fun disallowedUsage() {
            nonComposableSlot {
                Greeting() // disallowedCall
            }
        }
        """

        let ctx = try compile(userSource)
        let invocationDiagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0493" }
        let readOnlyDiagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0494" }
        #expect(invocationDiagnostics.count == 2, "\(ctx.diagnostics.diagnostics)")
        #expect(readOnlyDiagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")

        let nonComposableOffset = try utf8Offset(in: userSource, of: "Greeting() // nonComposableCall")
        let disallowedOffset = try utf8Offset(in: userSource, of: "Greeting() // disallowedCall")
        let readOnlyOffset = try utf8Offset(in: userSource, of: "Greeting() // readOnlyCall")

        try assertGreetingRange(
            invocationDiagnostics.first { $0.primaryRange?.start.offset == nonComposableOffset },
            offset: nonComposableOffset,
            ctx: ctx
        )
        try assertGreetingRange(
            invocationDiagnostics.first { $0.primaryRange?.start.offset == disallowedOffset },
            offset: disallowedOffset,
            ctx: ctx
        )
        try assertGreetingRange(readOnlyDiagnostics.first, offset: readOnlyOffset, ctx: ctx)
    }

    @Test
    func suppressionAndInlineAnonymousFunctionsAllowComposition() throws {
        let userSource = """
        package com.example

        import androidx.compose.runtime.Composable

        @Composable
        fun Greeting() {}

        @Suppress("COMPOSABLE_INVOCATION")
        fun suppressedCaller() {
            Greeting()
        }

        inline fun inlineSlot(block: () -> Unit) {
            block()
        }

        @Composable
        fun anonymousUsage() {
            inlineSlot(fun() {
                Greeting()
            })
        }
        """

        let ctx = try compile(userSource)
        let composableErrors = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0493" || $0.code == "KSWIFTK-SEMA-0494"
        }
        #expect(composableErrors.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    private func compile(_ userSource: String) throws -> CompilationContext {
        var compiled: CompilationContext?
        try withTemporaryFiles(contents: [composeRuntimeStubs, userSource]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            compiled = ctx
        }
        return try #require(compiled)
    }

    private func utf8Offset(in source: String, of needle: String) throws -> Int {
        let range = try #require(source.range(of: needle))
        return source[..<range.lowerBound].utf8.count
    }

    private func assertGreetingRange(_ diagnostic: Diagnostic?, offset: Int, ctx: CompilationContext) throws {
        let range = try #require(diagnostic?.primaryRange)
        #expect(range.start.file == range.end.file)
        #expect(range.start.offset == offset)
        #expect(range.end.offset == offset + "Greeting()".utf8.count)
        let bytes = [UInt8](ctx.sourceManager.contents(of: range.start.file))
        #expect(range.end.offset <= bytes.count)
        if range.end.offset <= bytes.count {
            #expect(String(decoding: bytes[range.start.offset ..< range.end.offset], as: UTF8.self) == "Greeting()")
        }
    }
}
#endif
