#if canImport(Testing)
@testable import CompilerCore
import CompilerJVMABI
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedExplicitJvmAccessorNamesRetainKotlinMemberProperties() throws {
        try withWorkspace { root in
            let provider = """
            package fixture
            class RenamedOnly {
                @get:JvmName("readOnly") val only: String get() = "only"
            }
            class RenamedValues {
                @get:JvmName("getDifferent") val actual: String get() = "actual"
                @get:JvmName("readValue") @set:JvmName("writeValue") var value: String = "value"
                @set:JvmName("writeOnly") var setterOnly: String = "setter"
                @get:JvmName("readNullable") val nullable: String? get() = null
                @get:JvmName("readGeneric") val generic: List<String> get() = listOf("generic")
                @get:JvmName("readHidden") @Deprecated("removed", level = DeprecationLevel.HIDDEN) val hidden: String get() = "hidden"
                @get:JvmName("readPrivate") private val secret: String get() = "private"
                @get:JvmName("readExtension") val String.extension: String get() = this
                var ordinary: String = "ordinary"
                fun getUnannotated(): String = "bean"
                @JvmName("physicalFunction") fun actualFunction(): String = "function"
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let result = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(result.exitCode == 0, "\(result.stderr)")
            let index = try JVMClasspathIndex.load([library.path], archiveJobs: 1)
            let single = try #require(index.classes["fixture/RenamedOnly"])
            let only = try #require(single.kotlinMemberProperties["only"])
            #expect(only.getter.name == "readOnly" && only.getter.hasExplicitJvmNameAnnotation)
            let info = try #require(index.classes["fixture/RenamedValues"])
            let actual = try #require(info.kotlinMemberProperties["actual"])
            #expect(actual.getter.name == "getDifferent" && actual.getter.descriptor == "()Ljava/lang/String;")
            let value = try #require(info.kotlinMemberProperties["value"])
            #expect(value.getter.name == "readValue" && value.setter?.name == "writeValue")
            #expect(value.isVar && value.setter?.hasExplicitJvmNameAnnotation == true)
            let setterOnly = try #require(info.kotlinMemberProperties["setterOnly"])
            #expect(setterOnly.getter.name == "getSetterOnly" && setterOnly.setter?.name == "writeOnly")
            #expect(info.kotlinMemberProperties["nullable"]?.sourceType == "kotlin.String?")
            #expect(info.kotlinMemberProperties["generic"]?.sourceType == "kotlin.collections.List<kotlin.String>")
            #expect(info.kotlinHiddenProperties.contains("hidden"))
            #expect(info.kotlinMemberProperties["hidden"] == nil && info.kotlinMemberProperties["secret"] == nil)
            #expect(info.kotlinMemberProperties["extension"] == nil && info.kotlinMemberProperties["ordinary"] == nil)
            #expect(info.methods.contains { $0.name == "physicalFunction" && $0.hasExplicitJvmNameAnnotation })
            #expect(info.methods.contains { $0.name == "getUnannotated" && !$0.hasExplicitJvmNameAnnotation })

            let manager = SourceManager()
            let context = CompilationContext(options: CompilerOptions(moduleName: "Fixture", inputs: [],
                outputPath: "/unused", emit: .jvmClass, target: .hostDefault(), includeStdlib: false),
                sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try index.inject(into: context)
            let projected = index.declarationFiles.map { String(decoding: manager.contents(of: $0), as: UTF8.self) }.joined(separator: "\n")
            for name in ["only", "actual", "nullable", "generic", "unannotated"] {
                #expect(projected.contains("val `\(name)`:"))
            }
            for name in ["value", "setterOnly", "ordinary"] { #expect(projected.contains("var `\(name)`:")) }
            for name in ["readOnly", "getDifferent", "readValue", "writeValue", "writeOnly", "readNullable", "readGeneric"] {
                #expect(!projected.contains("fun `\(name)`("))
            }
            #expect(!projected.contains("val `different`:"))
            #expect(projected.contains("fun `actualFunction`("))
            #expect(projected.contains("fun `readExtension`("))
            #expect(projected.contains("fun `getUnannotated`("))
            #expect(!projected.contains("val `hidden`:") && !projected.contains("val `secret`:"))
        }
    }

    @Test
    func importedKotlinCompanionsRetainTheirTypeAndValueProperties() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            @JvmInline value class Pixels(val raw: Float) {
                companion object {
                    val Bold: Pixels get() = Pixels(8f)
                    fun name(): String = "pixels"
                    @JvmStatic fun unit(): String = "px"
                }
            }
            interface Modifier {
                fun apply(value: Int): Int
                companion object : Modifier {
                    override fun apply(value: Int): Int = value + 1
                }
            }
            fun Modifier.padding(pixels: Pixels): Float = apply(pixels.raw.toInt()).toFloat()
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Modifier
            import api.Pixels
            import api.padding
            fun main() {
                println(Modifier.padding(Pixels.Bold))
                println(Pixels.name())
                println(Pixels.Companion.unit())
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "9.0\npixels\npx\n")
        }
    }

    @Test
    func importedUnnamedKotlinCompanionMembersRemainCallable() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api

            class Holder {
                companion object {
                    val Bold: Int get() = 8
                    fun name(): String = "pixels"
                }
            }
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Holder
            fun main() {
                println(Holder.Bold)
                println(Holder.name())
                println(Holder.Companion.name())
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "8\npixels\npixels\n")
        }
    }

    @Test
    func importedCompanionCoveredSuperclassUsesSignatureArguments() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            @file:OptIn(kotlin.ExperimentalStdlibApi::class)
            package fixture

            import kotlin.coroutines.AbstractCoroutineContextElement
            import kotlin.coroutines.AbstractCoroutineContextKey
            import kotlin.coroutines.Continuation
            import kotlin.coroutines.ContinuationInterceptor

            class ProbeDispatcher private constructor() :
                AbstractCoroutineContextElement(ContinuationInterceptor.Key),
                ContinuationInterceptor {

                companion object Key : AbstractCoroutineContextKey<ContinuationInterceptor, ProbeDispatcher>(
                    ContinuationInterceptor.Key,
                    { it as? ProbeDispatcher }
                ) {
                    val IO: ProbeDispatcher = ProbeDispatcher()
                }

                override fun <T> interceptContinuation(continuation: Continuation<T>): Continuation<T> = continuation
            }
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import fixture.ProbeDispatcher

            fun probeKey(): ProbeDispatcher.Key = ProbeDispatcher.Key
            """
            let classpath = [library.path, stdlib.path]
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: classpath)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            _ = app
        }
    }
}

extension JVMBackendTests {
    @Test
    func kotlinClasspathRetainsGenericMutablePropertyAccessors() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let library = """
            package fixture
            fun group(): Group = Group(listOf("start"))
            class Group(var values: List<String>) {
                var readOnlyHere: List<String> = listOf("fixed")
                    private set
            }
            """
            try library.write(to: root.appendingPathComponent("Group.kt"), atomically: true, encoding: .utf8)
            let reference = try jvmTool("kotlinc", ["Group.kt", "-jvm-target", "1.8", "-d", "dependency.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let dependency = root.appendingPathComponent("dependency.jar")
            let main = """
            import fixture.group
            fun main() {
                val group = group()
                println(group.values.first().uppercase())
                group.values = listOf("next")
                println(group.values.first().uppercase())
                println(group.readOnlyHere.first().uppercase())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", main)], classpath: [dependency.path, stdlib.path], expected: "START\nNEXT\nFIXED\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedKotlinObjectPropertiesUseTheirStaticGetterSignatures() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            object Dispatchers {
                @JvmStatic val IO: String get() = "io"
                @JvmStatic @get:JvmName("readDefault") val Default: String? get() = null
                @JvmStatic fun getLookalike(): String = "method"
            }
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Dispatchers
            fun main() {
                println(Dispatchers.IO)
                println(Dispatchers.Default ?: "fallback")
                println(Dispatchers.getLookalike())
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "io\nfallback\nmethod\n")

            let (_, rejected, errors) = try m22Build(
                root: root, sources: [("Missing.kt", "import api.Dispatchers\nfun invalid() = Dispatchers.lookalike")],
                name: "missing.jar", classpath: classpath
            )
            #expect(rejected != 0)
            #expect(errors.contains { $0.message.contains("Unresolved member function 'lookalike'") })
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedJavaInstanceFieldsReadAndWriteThroughJvmFields() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture;

            public class Metrics extends BaseMetrics {
                public float density = 2.0f;
                public final int width = 8;
                private int hidden = 99;
                public float getDensity() { return 99.0f; }
            }
            """
            try provider.write(to: root.appendingPathComponent("Metrics.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public class BaseMetrics {
                public float getDensity() { return 100.0f; }
            }
            """.write(to: root.appendingPathComponent("BaseMetrics.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("deps")
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency.path, "BaseMetrics.java", "Metrics.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency.path, own.path]
            let source = """
            import fixture.Metrics
            fun main() {
                val metrics = Metrics()
                println(metrics.density)
                metrics.density += 0.5f
                println(metrics.density)
                println(metrics.getDensity())
                println(metrics.width)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "2.0\n2.5\n99.0\n8\n")
            let rejected = """
            import fixture.Metrics
            fun reject(metrics: Metrics) { metrics.width = 10 }
            """
            let (_, rejectExit, _) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(rejectExit == 1)
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedInterfacePropertiesKeepGenericGetterTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package kotlinx.coroutines.flow
            interface Flow<out T>
            interface StateFlow<out T> : Flow<T>
            interface Clock { val offset: StateFlow<String> }
            class CurrentState : StateFlow<String>
            fun clock(): Clock = object : Clock { override val offset = CurrentState() }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import kotlinx.coroutines.flow.Clock
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.clock
            fun offset(clock: Clock): Flow<String> = clock.offset
            fun main() { println(offset(clock()).javaClass.simpleName) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "CurrentState\n")
        }
    }
}
#endif
