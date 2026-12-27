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
                includeStdlib: true, allowDynamicJVMPlugins: true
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
                includeStdlib: true, allowDynamicJVMPlugins: true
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

// The default-denial path is intentionally stdlib-free and uses no real
// plugin installation, JAVA_HOME, or process-global environment mutation.
@Suite
struct DynamicJvmPluginPolicyTests {
    @Test
    func externalPluginRequestIsRejectedBeforeRegistryLookup() {
        let ctx = makeCompilationContext(
            inputs: [], frontendFlags: ["-Xplugin=/nonexistent/example.jar"],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PLUGIN-0002" })
        #expect(!CompilerPluginRegistry.plugins(for: ctx.options).contains { $0 is JvmCompilerPlugin })
    }

    @Test
    func builtInPluginOptionsDoNotRequireExternalPluginOptIn() {
        let ctx = makeCompilationContext(
            inputs: [], frontendFlags: ["plugin:org.jetbrains.kotlin.allopen:annotation=example.Open"],
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        #expect(CompilerPluginRegistry.plugins(for: ctx.options).contains { $0.id == "org.jetbrains.kotlin.allopen" })
    }
}

#endif
