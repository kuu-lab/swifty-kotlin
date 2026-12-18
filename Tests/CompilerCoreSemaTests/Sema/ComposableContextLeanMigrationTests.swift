#if canImport(Testing)
import Foundation
@testable import CompilerCore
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
        let invocationDiagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0493")
        let readOnlyDiagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0494")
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
