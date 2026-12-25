#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct AnnotationContextDiagnosticsTests {}

extension AnnotationContextDiagnosticsTests {
    @Test
    func multipleMarkersKeepRequiredOrderAndFilterCurrentOptIn() {
        let ctx = makeContext("""
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @JsExport
        fun unconsented() {}

        @OptIn(WarningMarker::class)
        @JsExport
        fun currentWarningOptIn() {}

        @OptIn(ErrorMarker::class)
        @JsExport
        fun currentErrorOptIn() {}
        """)

        let diagnostics = optInDiagnostics(in: ctx)
        #expect(diagnostics.map(\.severity) == [.warning, .error, .error, .warning], "\(diagnostics)")
        #expect(diagnostics.map(\.message).map { $0.contains("WarningMarker") } == [true, false, false, true])
        #expect(diagnostics.map(\.message).map { $0.contains("ErrorMarker") } == [false, true, true, false])
    }

    @Test
    func fileAndGlobalOptInsSuppressOnlyTheirMarkers() {
        let fileOptIn = makeContext("""
        @file:OptIn(kotlin.js.WarningMarker::class)
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @JsExport
        fun fileOpted() {}
        """)
        let fileDiagnostics = optInDiagnostics(in: fileOptIn)
        #expect(fileDiagnostics.count == 1, "\(fileDiagnostics)")
        #expect(fileDiagnostics.first?.severity == .error)
        #expect(fileDiagnostics.first?.message.contains("ErrorMarker") == true)

        let globalOptIn = makeContext("""
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @JsExport
        fun globallyOpted() {}
        """, frontendFlags: ["opt-in=kotlin.js.WarningMarker"])
        let globalDiagnostics = optInDiagnostics(in: globalOptIn)
        #expect(globalDiagnostics.count == 1, "\(globalDiagnostics)")
        #expect(globalDiagnostics.first?.severity == .error)
        #expect(globalDiagnostics.first?.message.contains("ErrorMarker") == true)
    }

    @Test
    func enclosingScopeOptInAppliesToNestedJsExport() {
        let ctx = makeContext("""
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @OptIn(WarningMarker::class)
        class Enclosing {
            @JsExport
            fun nested() {}
        }
        """)

        let diagnostics = optInDiagnostics(in: ctx)
        #expect(diagnostics.count == 1, "\(diagnostics)")
        #expect(diagnostics.first?.severity == .error)
        #expect(diagnostics.first?.message.contains("ErrorMarker") == true)
    }

    @Test
    func moreThan4096RequiredMarkerEntriesKeepFirstOccurrenceOrder() {
        let markerEntries = Array(repeating: "@WarningMarker @ErrorMarker", count: 2_049).joined(separator: "\n")
        let ctx = makeContext("""
        package kotlin

        @Repeatable
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @Repeatable
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        object js {
            \(markerEntries)
            annotation class JsExport
        }

        @js.JsExport
        fun unconsented() {}
        """)

        let diagnostics = optInDiagnostics(in: ctx)
        #expect(diagnostics.map(\.severity) == [.warning, .error], "\(diagnostics)")
        #expect(diagnostics.map(\.message).map { $0.contains("WarningMarker") } == [true, false])
        #expect(diagnostics.allSatisfy { $0.message.hasSuffix("::class).'") }, "\(diagnostics)")
    }

    private func makeContext(
        _ source: String,
        frontendFlags: [String] = []
    ) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            frontendFlags: frontendFlags,
            includeStdlib: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        do {
            try runSema(ctx)
        } catch {
        }
        return ctx
    }

    private func optInDiagnostics(in ctx: CompilationContext) -> [Diagnostic] {
        ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
    }
}

extension AnnotationContextDiagnosticsTests {
        @Test
        func diagnosticsUseTheSelectedSiteAndPreserveTheirOrder() throws {
            let receiver = "KSWIFTK-SEMA-JS-STATIC-NOT-IN-CLASS-COMPANION"
            let visibility = "KSWIFTK-SEMA-JS-STATIC-ON-NON-PUBLIC-MEMBER"
            let constProperty = "KSWIFTK-SEMA-JS-STATIC-ON-CONST"
            let ctx = try semaContext(
                from: [
                    """
                    package kotlin.js
                    @Target(AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY,
                        AnnotationTarget.PROPERTY_GETTER, AnnotationTarget.PROPERTY_SETTER)
                    annotation class JsStatic
                    """,
                    """
                    package samples
                    import kotlin.js.JsStatic as Static

                    @Static
                    fun topLevel() {}

                    object Other {
                        @Static
                        private const val invalid: Int = 1
                    }

                    class Host {
                        companion object {
                            @get:Static
                            var visibleGetter: Int = 1
                                private set

                            @set:Static
                            var hiddenSetter: Int = 1
                                private set

                            @property:Static
                            var wholeProperty: Int = 1
                                private set

                            @get:Static
                            private val implicitGetter: Int = 1

                            private var directSetter: Int = 1
                                @Static
                                set(value) { field = value }
                        }
                    }
                    """,
                ],
                expecting: [
                    .error(receiver, containing: "Only members of class companion objects"),
                    .error(visibility, containing: "Only public members of class companion objects", count: 5),
                    .error(constProperty, containing: "'@JsStatic' annotation is useless for const."),
                ],
                includeStdlib: false
            )
            let ast = try #require(ctx.ast)
            let properties = ast.arena.declarations().compactMap { declaration -> PropertyDecl? in
                guard case let .propertyDecl(property) = declaration else { return nil }
                return property
            }
            func property(_ name: String) throws -> PropertyDecl {
                try #require(properties.first { ctx.interner.resolve($0.name) == name })
            }

            let invalid = try property("invalid")
            let hiddenSetter = try property("hiddenSetter")
            let wholeProperty = try property("wholeProperty")
            let implicitGetter = try property("implicitGetter")
            let directSetter = try property("directSetter")

            let invalidDiagnostics = ctx.errorDiagnostics.filter { $0.primaryRange == invalid.range }
            #expect(invalidDiagnostics.map(\.code) == [receiver, visibility, constProperty])
            #expect(ctx.diagnosticsWithCode(visibility, severity: .error).compactMap(\.primaryRange) == [
                invalid.range,
                try #require(hiddenSetter.setter).range,
                wholeProperty.range,
                implicitGetter.range,
                try #require(directSetter.setter).range,
            ])
        }
    }

extension AnnotationContextDiagnosticsTests {
    private var composeRuntimeStubs: String {
        """
        package androidx.compose.runtime

        annotation class Composable
        annotation class ReadOnlyComposable
        annotation class DisallowComposableCalls
        """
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
