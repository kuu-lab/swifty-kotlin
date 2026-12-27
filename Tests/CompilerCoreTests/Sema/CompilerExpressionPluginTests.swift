#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Built-in and dynamic compiler plugin tests for the Kotlin `assignment` plugin
/// (`org.jetbrains.kotlin.assignment`): rewrites `lhs = rhs` on annotated types
/// into `lhs.assign(rhs)` calls.
@Suite
struct CompilerPluginAssignmentTests {

    private let pluginFlag = "plugin:org.jetbrains.kotlin.assignment:annotation=com.example.SupportsAssignment"
    private let assignmentJarPath = "/opt/homebrew/Cellar/kotlin/2.4.21/libexec/lib/assignment-compiler-plugin.jar"

    @Test
    func testAssignmentPluginRewritesLocalAndMemberValAssignments() throws {
        let source = """
        package com.example

        annotation class SupportsAssignment

        @SupportsAssignment
        class StringProperty {
            var current: String = ""
            fun assign(value: String) {
                current = value
            }
        }

        class Task {
            val message = StringProperty()
        }

        fun test(): String {
            val localProp = StringProperty()
            localProp = "local-ok"

            val task = Task()
            task.message = "member-ok"
            return localProp.current + ":" + task.message.current
        }
        """
        let ctx = try loweringContext(from: [source], emit: .kirDump, frontendFlags: [pluginFlag], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Assignment plugin must rewrite val assignments cleanly, got: \(errors.map(\.message))")
        let sema = try #require(ctx.sema)
        #expect(sema.pluginOverloadedAssignments.count == 2, "Expected 2 overloaded assignment expressions recorded in Sema")
    }

    @Test
    func testWithoutAssignmentPluginRejectsValReassignment() throws {
        let source = """
        package com.example

        annotation class SupportsAssignment

        @SupportsAssignment
        class StringProperty {
            fun assign(value: String) {}
        }

        fun test() {
            val prop = StringProperty()
            prop = "hello"
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: [],
                includeStdlib: true
            )
            try runSema(ctx)
            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(errors.contains { $0.message.contains("Val cannot be reassigned") })
        }
    }

    @Test
    func testGenericPropertyWithAssignmentPlugin() throws {
        let source = """
        package com.example

        annotation class SupportsAssignment

        @SupportsAssignment
        class Property<T>(var value: T) {
            fun assign(newValue: T) {
                value = newValue
            }
        }

        class Config {
            val port = Property<Int>(8080)
        }

        fun test(): Int {
            val cfg = Config()
            cfg.port = 9090
            return cfg.port.value
        }
        """
        let ctx = try loweringContext(from: [source], emit: .kirDump, frontendFlags: [pluginFlag], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Generic Property<Int> assignment must succeed, got: \(errors.map(\.message))")
    }

    @Test
    func testDynamicAssignmentJarInspectAndSema() throws {
        guard FileManager.default.fileExists(atPath: assignmentJarPath) else {
            return
        }
        let inspect = try JvmPluginHostClient.shared.inspectPlugin(pluginJarPath: assignmentJarPath)
        #expect(inspect.pluginId == "org.jetbrains.kotlin.assignment")

        let source = """
        package com.example

        annotation class DynamicAssign

        @DynamicAssign
        class Holder {
            var v: Int = 0
            fun assign(x: Int) { v = x }
        }

        fun test(): Int {
            val h = Holder()
            h = 77
            return h.v
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let flags = [
                "-Xplugin=\(assignmentJarPath)",
                "plugin:org.jetbrains.kotlin.assignment:annotation=com.example.DynamicAssign",
            ]
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: flags,
                includeStdlib: true
            )
            try runSema(ctx)
            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(errors.isEmpty, "Dynamic assignment JAR must rewrite assignment cleanly, got: \(errors.map(\.message))")
        }
    }
}

/// Built-in and dynamic compiler plugin tests for `power-assert`
/// (`org.jetbrains.kotlin.powerassert`): rewrites assertion calls to capture
/// sub-expressions and render a diagnostic value diagram on failure.
@Suite
struct CompilerPluginPowerAssertTests {

    private let pluginFlag = "plugin:org.jetbrains.kotlin.powerassert:function=kotlin.require"
    private let powerAssertJarPath = "/opt/homebrew/Cellar/kotlin/2.4.21/libexec/lib/power-assert-compiler-plugin.jar"

    @Test
    func testPowerAssertRecordsCallAndCapturesInSemaAndKIR() throws {
        let source = """
        package com.example

        fun checkSum(a: Int, b: Int, c: Int) {
            require(a + b == c)
        }
        """
        let ctx = try loweringContext(from: [source], emit: .kirDump, frontendFlags: [pluginFlag], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Power-assert compilation must succeed cleanly, got: \(errors.map(\.message))")

        let sema = try #require(ctx.sema)
        #expect(sema.powerAssertCalls.count == 1, "Expected 1 power-assert call recorded in Sema")
        let callInfo = try #require(sema.powerAssertCalls.values.first)
        #expect(callInfo.callLineText.contains("require(a + b == c)"))
        #expect(callInfo.captureExprs.count >= 4, "Expected captures for a, +, b, ==, c, got: \(callInfo.captureExprs.count)")
    }

    @Test
    func testPowerAssertShortCircuitRecordsOnlyOverallCaptureInSema() throws {
        let source = """
        package com.example

        fun expensive(value: Boolean): Boolean = value

        fun check(enabled: Boolean) {
            require(enabled && expensive(enabled))
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: [pluginFlag],
                includeStdlib: true
            )
            try runSema(ctx)
            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(errors.isEmpty, "Power-assert short-circuit compilation must succeed: \(errors.map(\.message))")

            let sema = try #require(ctx.sema)
            let callInfo = try #require(sema.powerAssertCalls.values.first)
            #expect(callInfo.captureExprs.count == 1, "Short-circuit operators capture only the overall result")
        }
    }

    @Test
    func testPowerAssertSkipsCallWithExplicitMessageLambda() throws {
        let source = """
        package com.example

        fun checkSum(a: Int, b: Int) {
            require(a == b) { "explicit custom message" }
        }
        """
        let ctx = try semaContext(from: [source], emit: .kirDump, frontendFlags: [pluginFlag], includeStdlib: true)
        let sema = try #require(ctx.sema)
        #expect(sema.powerAssertCalls.isEmpty, "Call with explicit message lambda must not be rewritten")
    }

    @Test
    func testDynamicPowerAssertJarInspectAndSema() throws {
        guard FileManager.default.fileExists(atPath: powerAssertJarPath) else {
            return
        }
        let inspect = try JvmPluginHostClient.shared.inspectPlugin(pluginJarPath: powerAssertJarPath)
        #expect(inspect.pluginId == "org.jetbrains.kotlin.powerassert")
        #expect(inspect.options.contains(where: { $0.name == "function" }))

        let source = """
        package com.example

        fun testAssert(x: Int, y: Int) {
            assert(x == y)
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let flags = [
                "-Xplugin=\(powerAssertJarPath)",
            ]
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: flags,
                includeStdlib: true
            )
            try runToLowering(ctx)
            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(errors.isEmpty, "Dynamic power-assert JAR must compile cleanly, got: \(errors.map(\.message))")
            let sema = try #require(ctx.sema)
            #expect(sema.powerAssertFunctions.contains("kotlin.assert"))
            #expect(sema.powerAssertCalls.count == 1)
        }
    }
}

@Suite
struct CompilerPluginComposeTests {
    private let composeRuntimeStubs = """
    package androidx.compose.runtime

    @Target(
        AnnotationTarget.FUNCTION,
        AnnotationTarget.TYPE,
        AnnotationTarget.TYPE_PARAMETER,
        AnnotationTarget.PROPERTY,
        AnnotationTarget.PROPERTY_GETTER
    )
    annotation class Composable

    @Target(AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY_GETTER)
    annotation class ReadOnlyComposable

    @Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.TYPE)
    annotation class DisallowComposableCalls

    @Target(AnnotationTarget.CLASS)
    annotation class Stable

    @Target(AnnotationTarget.CLASS)
    annotation class Immutable

    interface Composer {
        fun record(tag: String)
    }

    val currentComposer: Composer?
        @Composable get() = null
    """

    @Test
    func composableFunctionsInjectComposerAndChangedParametersInKIR() throws {
        let userSource = """
        package com.example

        import androidx.compose.runtime.Composable
        import androidx.compose.runtime.Composer
        import androidx.compose.runtime.Stable
        import androidx.compose.runtime.currentComposer

        @Stable
        class UiState(val label: String)

        @Composable
        fun Leaf(text: String) {
            currentComposer?.record(text)
        }

        @Composable
        fun Screen(state: UiState) {
            Leaf(state.label)
        }

        @Suppress("COMPOSABLE_INVOCATION")
        fun render(composer: Composer) {
            Screen(UiState("hello"))
        }
        """

        let ctx = try loweringContext(from: [composeRuntimeStubs, userSource], emit: .kirDump, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors: \(errors.map(\.message))")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        #expect(sema.composePluginEnabled)
        #expect(sema.composeComposerSymbol != nil)

        let leafSym = try #require(ctx.symbol("com.example.Leaf"))
        let screenSym = try #require(ctx.symbol("com.example.Screen"))
        let uiStateSym = try #require(ctx.symbol("com.example.UiState"))
        #expect(sema.composableFunctions.contains(leafSym))
        #expect(sema.composableFunctions.contains(screenSym))
        #expect(sema.stableAnnotatedSymbols.contains(uiStateSym))

        let module = try #require(ctx.kir)
        let leafFunc = try #require(module.arena.function(for: leafSym))
        let screenFunc = try #require(module.arena.function(for: screenSym))

        // Original params (`text: String` / `state: UiState`) + `$composer: Composer?` + `$changed: Int`
        #expect(leafFunc.params.count == 3)
        #expect(screenFunc.params.count == 3)
        #expect(sema.symbols.symbol(leafFunc.params[1].symbol)?.name == interner.intern("$composer"))
        #expect(sema.symbols.symbol(leafFunc.params[2].symbol)?.name == interner.intern("$changed"))

        // Screen's call to Leaf receives the propagated `$composer` and `$changed` arguments (3 total args)
        let leafCall = screenFunc.body.first { instr in
            if case let .call(sym, _, _, _, _, _, _, _) = instr {
                return sym == leafSym
            }
            return false
        }
        if case let .call(_, _, args, _, _, _, _, _) = leafCall {
            #expect(args.count == 3)
        } else {
            Issue.record("Expected lowered call from Screen to Leaf")
        }
    }

    @Test
    func composableLambdaParameterAllowsNestedComposableCalls() throws {
        let userSource = """
        package com.example

        import androidx.compose.runtime.Composable

        @Composable
        fun Text(v: String) {}

        @Composable
        fun Column(content: @Composable () -> Unit) {
            content()
        }

        @Composable
        fun App() {
            Column {
                Text("ok")
            }
        }
        """

        let ctx = try kirContext(from: [composeRuntimeStubs, userSource], emit: .kirDump, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors: \(errors.map(\.message))")
    }

    @Test
    func composableValidationDiagnostics() throws {
        let badSource = """
        package com.example

        import androidx.compose.runtime.Composable
        import androidx.compose.runtime.DisallowComposableCalls
        import androidx.compose.runtime.ReadOnlyComposable

        @Composable
        fun Greeting() {}

        @Composable
        suspend fun badSuspend() {}

        @Composable
        fun main() {}

        @Composable
        var badVar: Int = 1

        @Composable
        val badBackingField: Int = 2

        fun nonComposableCaller() {
            Greeting()
        }

        @Composable
        @ReadOnlyComposable
        fun readOnlyCaller() {
            Greeting()
        }

        @Composable
        inline fun nonComposableSlot(block: @DisallowComposableCalls () -> Unit) {
            block()
        }

        @Composable
        fun disallowedUsage() {
            nonComposableSlot {
                Greeting()
            }
        }
        """

        try withTemporaryFiles(contents: [composeRuntimeStubs, badSource]) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .kirDump, includeStdlib: true)
            try runToKIR(ctx)
            let codes = ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
            #expect(codes.contains("KSWIFTK-SEMA-0490")) // @Composable suspend fun
            #expect(codes.contains("KSWIFTK-SEMA-0491")) // @Composable main
            #expect(codes.contains("KSWIFTK-SEMA-0492")) // @Composable var / backing field
            #expect(codes.contains("KSWIFTK-SEMA-0493")) // non-composable / @DisallowComposableCalls invocation
            #expect(codes.contains("KSWIFTK-SEMA-0494")) // non-readonly call inside @ReadOnlyComposable
        }
    }

    @Test
    func dynamicComposeCompilerPluginJarInspectionAndBridge() throws {
        let composeJarPath = "/opt/homebrew/Cellar/kotlin/2.4.21/libexec/lib/compose-compiler-plugin.jar"
        guard FileManager.default.fileExists(atPath: composeJarPath),
              JvmPluginHostClient.shared.findJavaExecutable() != nil
        else { return }

        let inspection = try JvmPluginHostClient.shared.inspectPlugin(pluginJarPath: composeJarPath)
        #expect(inspection.pluginId == "androidx.compose.compiler.plugins.kotlin")
        #expect(!inspection.options.isEmpty)

        let plan = try JvmPluginHostClient.shared.transformSema(
            pluginJarPath: composeJarPath,
            options: ["sourceInformation": ["true"]],
            classes: []
        )
        #expect(plan.composeEnabled == true)
    }
}
#endif
