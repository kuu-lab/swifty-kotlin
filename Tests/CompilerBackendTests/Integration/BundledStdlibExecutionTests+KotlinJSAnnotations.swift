import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testKotlinJSAnnotationSyntaxOnNativeTarget() throws {
        try compileAndRunKotlin(
            """
            @JsName("myRenamedFunction")
            fun namedFunction(): String = "renamed"

            @JsExport
            class ExportedClass {
                val value: Int = 42

                @JsName("computeDouble")
                fun compute(): Int = value * 2
            }

            // This native-target smoke checks the accepted annotation syntax.
            // JS module linking is outside this backend, so use a body-backed class.
            @JsModule("some-npm-package")
            @JsName("SomeModuleClass")
            class ModuleAnnotatedClass {
                fun doSomething(): String = "native"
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
