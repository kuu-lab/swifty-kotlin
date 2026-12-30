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

    @Test(arguments: [0, 1, 2])
    func captureTreePreservesPreorderAndMissingChildRows(_ missing: Int) throws {
        typealias Planner = LeanPowerAssertCapturePlanner
        let ids = (0 ..< 5).map { ExprID(rawValue: Int32($0)) }
        let name = StringInterner().intern("value")
        let ranges = [makeRange(start: 0, end: 12), makeRange(start: 0, end: 1),
                      makeRange(start: 4, end: 12), makeRange(start: 5, end: 12),
                      makeRange(start: 5, end: 6)]
        let expressions: [Expr] = [
            .binary(op: .add, lhs: ids[1], rhs: ids[2], range: ranges[0]),
            .nameRef(name, ranges[1]),
            .unaryExpr(op: .unaryMinus, operand: ids[3], range: ranges[2]),
            .memberCall(receiver: ids[4], callee: name, typeArgs: [], args: [], range: ranges[3]),
            .nameRef(name, ranges[4]),
        ]
        var visits: [String] = []
        let captures = Planner.captures(rootExprID: ids[0], baseOffset: 0, callText: "a + -b.value",
            expression: { id in
                visits.append("e\(id.rawValue)")
                return missing == 1 && id == ids[4] ? nil : expressions[Int(id.rawValue)]
            }, range: { id in
                visits.append("r\(id.rawValue)")
                return missing == 2 && id == ids[4] ? nil : ranges[Int(id.rawValue)]
            })
        let rows: [Planner.CaptureNode] = [
            .init(kind: .binary, exprID: 0, start: 0, finish: 12, firstChild: 1, secondChild: 2, hasRange: true),
            .init(kind: .nameRef, exprID: 1, finish: 1, hasRange: true),
            .init(kind: .unary, exprID: 2, start: 4, finish: 12, firstChild: 3, hasRange: true),
            .init(kind: .memberCall, exprID: 3, start: 5, finish: 12, firstChild: 4, hasRange: true),
            missing == 0 ? .init(kind: .nameRef, exprID: 4, start: 5, finish: 6, hasRange: true) : .init(exprID: 4),
        ]
        #expect(captures == Planner.captures(nodes: rows, rootIndex: 0, baseOffset: 0, callText: "a + -b.value"))
        #expect(captures != nil)
        #expect(visits == ["e0", "r0", "e1", "r1", "e2", "r2", "e3", "r3", "e4"] + (missing == 1 ? [] : ["r4"]))
    }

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

    private final class TransformRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [[String]] = []

        func plan(classes: [JvmSemaClassPayload]) -> JvmSemaTransformPlan {
            let names = classes.map(\.fqName).filter { $0 == "First" || $0 == "Second" }
            lock.lock()
            calls.append(names)
            lock.unlock()
            return JvmSemaTransformPlan(classesToOpen: names, syntheticMethods: names.map {
                JvmSyntheticMethodPlan(classFqName: $0, name: "generated", returnType: "kotlin.Int",
                                       defaultIntReturn: $0 == "First" ? 11 : 22)
            })
        }

        func snapshot() -> [[String]] {
            lock.lock()
            defer { lock.unlock() }
            return calls
        }
    }

    @Test
    func contextOwnsDynamicPluginPlanAcrossSemaAndLowering() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let jar = root.appendingPathComponent("fixture.jar")
        try Data("fixture".utf8).write(to: jar)
        let cache = DynamicJvmPluginCache()
        let recorder = TransformRecorder()
        var inspections = 0
        func load(_ options: CompilerOptions) -> [any CompilerPlugin] {
            cache.plugins(for: options, inspect: { _ in
                inspections += 1
                return JvmPluginInspectionResult(pluginId: "fixture", commandLineProcessor: "", registrar: "", options: [])
            }, makePlugin: { path, descriptor, fallback in
                JvmCompilerPlugin(jarPath: path, descriptor: descriptor, fallbackIDPath: fallback,
                                  transform: { _, _, classes in recorder.plan(classes: classes) })
            })
        }

        try withTemporaryFiles(contents: ["class First", "class Second"]) { paths in
            func context(_ path: String) -> CompilationContext {
                makeCompilationContext(inputs: [path], frontendFlags: ["-Xplugin=\(jar.path)"],
                                       includeStdlib: false, allowDynamicJVMPlugins: true)
            }
            let first = context(paths[0]), second = context(paths[1])
            let p1 = try #require(first.compilerPlugins(using: load).compactMap { $0 as? JvmCompilerPlugin }.first)
            let p2 = try #require(second.compilerPlugins(using: load).compactMap { $0 as? JvmCompilerPlugin }.first)
            #expect(p1 !== p2)
            #expect(inspections == 1)
            #expect(p1.planBox.plan == nil && p2.planBox.plan == nil)
            try runSema(first)
            try runSema(second)
            #expect(!first.diagnostics.hasError && !second.diagnostics.hasError)
            #expect(recorder.snapshot() == [["First"], ["Second"]])
            #expect(p1.planBox.plan?.classesToOpen == ["First"])
            #expect(p2.planBox.plan?.classesToOpen == ["Second"])

            for (ctx, plugin, name, value) in [(first, p1, "First", 11), (second, p2, "Second", 22)] {
                let again = try #require(ctx.compilerPlugins().compactMap { $0 as? JvmCompilerPlugin }.first)
                #expect(again === plugin)
                let method = try #require(plugin.planBox.syntheticMethodSymbols.first)
                #expect(plugin.planBox.syntheticMethodSymbols.count == 1)
                #expect(method.value.classFqName == name)
                try BuildKIRPhase().run(ctx)
                try LoweringPhase().run(ctx)
                let kir = try #require(ctx.kir)
                let function = try #require(kir.arena.function(for: method.key))
                #expect(function.body.contains {
                    if case .constValue(_, .intLiteral(let actual)) = $0 { return actual == Int64(value) }
                    return false
                })
            }
            #expect(recorder.snapshot() == [["First"], ["Second"]])
        }
    }

    @Test
    func dynamicCacheReevaluatesSamePathWhenBytesChangeEvenWithSameSizeAndDate() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let jar = root.appendingPathComponent("fixture.jar")
        try Data("one".utf8).write(to: jar)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: jar.path)
        let initialDate = try #require((try fm.attributesOfItem(atPath: jar.path))[.modificationDate] as? Date)

        let options = makeCompilationContext(
            inputs: [], frontendFlags: ["-Xplugin=\(jar.path)"], includeStdlib: false,
            allowDynamicJVMPlugins: true
        ).options
        let cache = DynamicJvmPluginCache()
        var inspected = 0
        func inspect(_ path: String) throws -> JvmPluginInspectionResult {
            inspected += 1
            #expect(path == jar.resolvingSymlinksInPath().standardizedFileURL.path)
            return JvmPluginInspectionResult(
                pluginId: try String(contentsOfFile: path, encoding: .utf8),
                commandLineProcessor: "fixture", registrar: "", options: []
            )
        }
        func plugin() throws -> JvmCompilerPlugin {
            let plugins = cache.plugins(for: options, inspect: inspect)
            return try #require(plugins.compactMap { $0 as? JvmCompilerPlugin }.first)
        }
        let first = try plugin()
        let firstHit = try plugin()
        #expect(first.id == "one")
        #expect(firstHit.id == "one")
        #expect(inspected == 1)

        // Rewrite in place with the same byte count and restore the timestamp.
        try Data("two".utf8).write(to: jar)
        try fm.setAttributes([.modificationDate: initialDate], ofItemAtPath: jar.path)
        #expect((try fm.attributesOfItem(atPath: jar.path))[.modificationDate] as? Date == initialDate)
        let second = try plugin()
        let secondHit = try plugin()
        #expect(second.id == "two")
        #expect(secondHit.id == "two")
        #expect(inspected == 2)

        // Replacing the file atomically with an earlier digest must not restore
        // the older cached plugin instance.
        try Data("one".utf8).write(to: jar, options: .atomic)
        let third = try plugin()
        #expect(third.id == "one")
        #expect(inspected == 3)

        var changedOptions = options
        changedOptions.frontendFlags.append("plugin:fixture:key=value")
        _ = cache.plugins(for: changedOptions, inspect: inspect)
        #expect(inspected == 4)
    }

    @Test
    func dynamicCacheDoesNotPublishIdentityChangedDuringInspection() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let jar = root.appendingPathComponent("fixture.jar")
        try Data("old".utf8).write(to: jar)
        let options = makeCompilationContext(
            inputs: [], frontendFlags: ["-Xplugin=\(jar.path)"], includeStdlib: false,
            allowDynamicJVMPlugins: true
        ).options
        let cache = DynamicJvmPluginCache()
        var inspected = 0
        func inspect(_ path: String) throws -> JvmPluginInspectionResult {
            inspected += 1
            let id = try String(contentsOfFile: path, encoding: .utf8)
            if inspected == 1 { try Data("new".utf8).write(to: jar) }
            return JvmPluginInspectionResult(pluginId: id, commandLineProcessor: "", registrar: "", options: [])
        }
        #expect(cache.plugins(for: options, inspect: inspect).count == CompilerPluginRegistry.builtins.count)
        let next = cache.plugins(for: options, inspect: inspect)
        #expect(next.contains { $0.id == "new" })
        #expect(inspected == 2)
        #expect(cache.plugins(for: options, inspect: inspect).contains { $0.id == "new" })
        #expect(inspected == 2)
    }

    @Test
    func dynamicCacheRejectsNonRegularFilesAndPreservesAliasFallbackID() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("target.jar")
        let alias = root.appendingPathComponent("alias.jar")
        let directory = root.appendingPathComponent("directory.jar", isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let cache = DynamicJvmPluginCache()
        let flags = ["-Xplugin=\(directory.path)", "-Xplugin=\(alias.path)",
                     "-Xplugin=\(target.path)\u{0000}.suffix"]
        let denied = makeCompilationContext(inputs: [], frontendFlags: flags, includeStdlib: false).options
        var allowed = denied
        allowed.allowDynamicJVMPlugins = true
        var inspected: [String] = []
        func inspect(_ path: String) -> JvmPluginInspectionResult {
            inspected.append(path)
            return JvmPluginInspectionResult(pluginId: "", commandLineProcessor: "", registrar: "", options: [])
        }
        #expect(cache.plugins(for: denied, inspect: inspect).count == CompilerPluginRegistry.builtins.count)
        #expect(cache.plugins(for: allowed, inspect: inspect).count == CompilerPluginRegistry.builtins.count)
        #expect(inspected.isEmpty)

        try Data("fixture".utf8).write(to: target)
        try fm.createSymbolicLink(atPath: alias.path, withDestinationPath: target.path)
        let plugins = cache.plugins(for: allowed, inspect: inspect)
        let plugin = try #require(plugins.compactMap { $0 as? JvmCompilerPlugin }.first)
        let canonical = target.resolvingSymlinksInPath().standardizedFileURL.path
        #expect(inspected == [canonical])
        #expect(plugin.jarPath == canonical)
        #expect(plugin.id == "alias.jar")

        try fm.removeItem(at: target)
        #expect(cache.plugins(for: allowed, inspect: inspect).count == CompilerPluginRegistry.builtins.count)
        #expect(inspected.count == 1)
    }

    @Test
    func inspectedNoArgOwnsOnlyAnUnambiguousAdmittedArtifact() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let noArgID = NoArgPlugin().id
        let primary = root.appendingPathComponent("actual.jar")
        let alias = root.appendingPathComponent("alias.jar")
        let namesake = root.appendingPathComponent(noArgID)
        let other = root.appendingPathComponent("other.jar")
        let distinct = root.appendingPathComponent("distinct.jar")
        try Data("primary".utf8).write(to: primary)
        try Data("namesake".utf8).write(to: namesake)
        try Data("other".utf8).write(to: other)
        try Data("distinct".utf8).write(to: distinct)
        try fm.createSymbolicLink(at: alias, withDestinationURL: primary)
        let cache = DynamicJvmPluginCache()
        let builtinIDs = CompilerPluginRegistry.builtins.map(\.id)
        var inspected = 0
        func load(_ jars: [URL], allowed: Bool = true, fail: Bool = false) -> [any CompilerPlugin] {
            let options = makeCompilationContext(
                inputs: [], frontendFlags: jars.map { "-Xplugin=\($0.path)" },
                includeStdlib: false, allowDynamicJVMPlugins: allowed
            ).options
            return cache.plugins(for: options, inspect: { path in
                inspected += 1
                if fail { throw CocoaError(.fileReadUnknown) }
                let file = URL(fileURLWithPath: path).lastPathComponent
                let id = file == namesake.lastPathComponent ? "" : file == other.lastPathComponent ? "fixture" : noArgID
                return JvmPluginInspectionResult(pluginId: id, commandLineProcessor: "", registrar: "", options: [])
            })
        }
        #expect(load([primary], allowed: false).map(\.id) == builtinIDs)
        #expect(inspected == 0)
        #expect(load([primary], fail: true).map(\.id) == builtinIDs)
        cache.clear()
        let fallback = load([namesake])
        #expect(fallback.contains { $0 is NoArgPlugin })
        #expect(fallback.compactMap { $0 as? JvmCompilerPlugin }.map(\.id) == [noArgID])
        let repeated = load([other, primary, alias, primary, namesake])
        #expect(repeated.filter { !($0 is JvmCompilerPlugin) }.map(\.id) == builtinIDs.filter { $0 != noArgID })
        let dynamic = repeated.compactMap { $0 as? JvmCompilerPlugin }
        #expect(dynamic.map(\.descriptor.pluginId) == ["fixture", noArgID, ""])
        #expect(dynamic[1].jarPath == primary.resolvingSymlinksInPath().standardizedFileURL.path)
        let ambiguous = load([primary, distinct])
        #expect(ambiguous.filter { !($0 is JvmCompilerPlugin) }.map(\.id) == builtinIDs)
        #expect(ambiguous.compactMap { $0 as? JvmCompilerPlugin }.map(\.descriptor.pluginId) == [noArgID, noArgID])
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

        @Suppress("UNUSED_PARAMETER", "COMPOSABLE_INVOCATION")
        fun suppressedCaller() { Greeting() }

        @Suppress("UNUSED_PARAMETER")
        fun unsuppressedCaller() { Greeting() }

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

            let suppressed = try #require(badSource.range(of: "fun suppressedCaller() { Greeting() }"))
            let unsuppressed = try #require(badSource.range(of: "fun unsuppressedCaller() { Greeting() }"))
            func invocationErrors(in sourceRange: Range<String.Index>) -> [Diagnostic] {
                let lower = badSource.utf8.distance(from: badSource.startIndex, to: sourceRange.lowerBound)
                let upper = badSource.utf8.distance(from: badSource.startIndex, to: sourceRange.upperBound)
                return ctx.diagnostics.diagnostics.filter { diagnostic in
                    guard diagnostic.code == "KSWIFTK-SEMA-0493",
                          let range = diagnostic.primaryRange,
                          ctx.sourceManager.path(of: range.start.file) == paths[1]
                    else { return false }
                    return range.start.offset >= lower && range.start.offset < upper
                }
            }
            #expect(invocationErrors(in: suppressed).isEmpty)
            #expect(!invocationErrors(in: unsuppressed).isEmpty)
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
