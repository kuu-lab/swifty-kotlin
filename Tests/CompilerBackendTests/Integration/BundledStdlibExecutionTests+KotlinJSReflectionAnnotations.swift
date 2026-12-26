@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func kotlinJsCreateInstanceUsesSharedConstructorPath() throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(kotlin.js.ExperimentalJsReflectionCreateInstance::class)
            import kotlin.reflect.KClass
            import kotlin.reflect.createInstance

            var defaultEvaluationCount = 0
            fun nextDefaultValue(): Int {
                defaultEvaluationCount += 1
                return 40 + defaultEvaluationCount
            }

            class ExportedBox(val value: Int = 7)
            class NoArgBox(val value: Int) {
                constructor() : this(42)
            }
            class SideEffectDefault(val value: Int = nextDefaultValue())
            class RequiredConstructor(val value: Int)
            class MultipleEligibleConstructors(val value: Int = 7) {
                constructor() : this(42)
            }

            fun main() {
                println(ExportedBox::class.createInstance().value)
                println(NoArgBox::class.createInstance().value)
                println(SideEffectDefault::class.createInstance().value)
                println(defaultEvaluationCount)
                println(SideEffectDefault::class.createInstance().value)
                println(defaultEvaluationCount)

                val createInstanceReference = ExportedBox::class::createInstance
                println("${ExportedBox::class.simpleName}:${createInstanceReference.name}:${ExportedBox::class.createInstance().value}")

                val unboundCreateInstanceReference = KClass<ExportedBox>::createInstance
                println("${unboundCreateInstanceReference.name}:${unboundCreateInstanceReference(ExportedBox::class).value}")

                try {
                    RequiredConstructor::class.createInstance()
                    println("required:unexpected")
                } catch (error: IllegalArgumentException) {
                    println("required:rejected")
                }

                try {
                    MultipleEligibleConstructors::class.createInstance()
                    println("multiple:unexpected")
                } catch (error: IllegalArgumentException) {
                    println("multiple:rejected")
                }
            }
            """,
            expectedOutput: "7\n42\n41\n1\n42\n2\nExportedBox:createInstance:7\ncreateInstance:7\nrequired:rejected\nmultiple:rejected\n",
            moduleName: "KotlinJSReflectionCreateInstance",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [true, false])
    func kotlinJsCreateInstanceOptInIsAvailableFromSourceAndLibraryMetadata(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let source = """
        import kotlin.reflect.createInstance

        class Box
        fun instantiate() = Box::class.createInstance()
        """

        try withTemporaryFile(contents: source) { inputPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: outputBase + ".kir") }

            let options = makeTestOptions(
                moduleName: "KotlinJSReflectionCreateInstanceOptIn",
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .kirDump,
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
            )
            let result = makeTestDriver().runForTesting(options: options)
            let optInDiagnostics = result.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-OPT-IN"
            }

            #expect(result.exitCode == 0, "Compilation failed: \(result.diagnostics)")
            #expect(optInDiagnostics.count == 1, "Expected a createInstance opt-in warning, got: \(result.diagnostics)")
            #expect(optInDiagnostics.allSatisfy {
                if case .warning = $0.severity { return true }
                return false
            }, "ExperimentalJsReflectionCreateInstance should require warning-level opt-in")
        }
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testKotlinJSAnnotationSyntaxOnNativeTarget() throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(kotlin.js.ExperimentalJsExport::class)

            @JsName("myRenamedFunction")
            fun namedFunction(): String = "renamed"

            @JsExport
            class ExportedClass {
                val value: Int = 42

                @JsName("computeDouble")
                fun compute(): Int = value * 2
            }

            fun main() {
                val exported = ExportedClass()
                println(exported.value)
                println(exported.compute())
                println(namedFunction())
                println("js_api ok")
            }
            """,
            expectedOutput: "42\n84\nrenamed\njs_api ok\n",
            moduleName: "KUU1481KotlinJSAnnotations"
        )
    }

    @Test
    func testKotlinJSAnnotationsViewsAndReflectionEndToEnd() throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(
                kotlin.js.ExperimentalJsFileName::class,
                kotlin.js.ExperimentalJsExport::class,
                kotlin.js.ExperimentalJsStatic::class,
                kotlin.js.ExperimentalJsCollectionsApi::class,
                kotlin.js.ExperimentalJsReflectionCreateInstance::class
            )
            @file:kotlin.js.JsFileName("JsAnnotationsCase")

            import kotlin.js.collections.toList
            import kotlin.js.collections.toMap
            import kotlin.js.collections.toSet
            import kotlin.reflect.createInstance

            @kotlin.js.JsExport
            class ExportedBox(val value: Int = 7)

            @kotlin.js.JsExport
            class JsHolder {
                companion object {
                    @kotlin.js.JsStatic
                    fun message(): String = "js-annotations"
                }
            }

            fun collectionSummary(): String {
                val map = mutableMapOf("a" to 1, "b" to 2)
                val set = mutableSetOf("x", "y", "z")
                val list = listOf(1, 2, 3, 4)
                return "${map.asJsMapView().toMap().size}:${set.asJsSetView().toSet().size}:${list.asJsReadonlyArrayView().toList().size}"
            }

            fun reflectionApiToken(): String {
                val factory = (ExportedBox::class)::createInstance
                val instance = ExportedBox::class.createInstance()
                check(factory().value == 7)
                return "${ExportedBox::class.simpleName}:${factory.name}:${instance.value}"
            }

            fun main() {
                println(JsHolder.message())
                println(collectionSummary())
                println(reflectionApiToken())
            }
            """,
            expectedOutput: "js-annotations\n2:3:4\nExportedBox:createInstance:7\n",
            moduleName: "KotlinJSAnnotationsViewsAndReflection"
        )
    }

    @Test
    func testKotlinJSExperimentalMarkerAnnotationsPropagateWithoutExporting() throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(kotlin.js.ExperimentalJsExport::class, kotlin.js.ExperimentalJsStatic::class)

            @kotlin.js.ExperimentalJsExport
            class ExportedBox(val value: Int = 7)

            object JsHolder {
                @kotlin.js.ExperimentalJsStatic
                fun message(): String = "js-annotations"
            }

            fun main() {
                println(JsHolder.message())
                println(ExportedBox().value)
            }
            """,
            expectedOutput: "js-annotations\n7\n",
            moduleName: "KotlinJSExperimentalMarkers"
        )
    }
}
