#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func reflectedReturnTypesRenderLogicalKotlinMetadata(mode: EmitMode) throws {
        try runRuntimeParity("""
        import kotlin.reflect.KCallable
        class Sample(val value: Int)
        fun answer(): String = "answer"
        fun optional(): String? = null
        fun nested(): List<String?> = listOf("value", null)
        fun star(): List<*> = listOf(1)
        fun callback(): ((Int) -> String)? = null
        fun extension(): String.(Int) -> String = { n -> this + n.toString() }
        fun <T> identity(value: T): T = value
        fun read(callable: KCallable<*>): String = callable.returnType.toString()
        fun main() {
            println(read(::answer)); println(read(Sample::value))
            println(read(::optional)); println(read(::nested)); println(read(::star))
            println(read(::callback)); println(read(::extension))
            val generic: (String) -> String = ::identity
            println(read(generic as KCallable<*>))
            println(Sample::class.constructors.iterator().next().returnType.toString())
            println((null as KCallable<*>?)?.returnType == null)
        }
        """, expected: "kotlin.String\nkotlin.Int\nkotlin.String?\nkotlin.collections.List<kotlin.String?>\nkotlin.collections.List<*>\n((kotlin.Int) -> kotlin.String)?\nkotlin.String.(kotlin.Int) -> kotlin.String\nT\nSample\ntrue\n", mode: mode)
        
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func reflectedFunctionReceiversMatchForeignSuspendMetadata(mode: EmitMode) throws {
        try runRuntimeParity("""
        fun callbackReceiver(): ((Int) -> String).() -> Unit = {}
        fun nullableCallbackReceiver(): (((Int) -> String)?).() -> Unit = {}
        fun suspendCallbackReceiver(): (suspend (Int) -> String).() -> Unit = {}
        fun nullableSuspendCallbackReceiver(): ((suspend (Int) -> String)?).() -> Unit = {}
        fun extensionReceiver(): (String.(Int) -> Boolean).() -> Unit = {}
        fun ordinaryReceiver(): String.() -> Unit = {}
        fun main() {
            println(::callbackReceiver.returnType.toString())
            println(::nullableCallbackReceiver.returnType.toString())
            println(::suspendCallbackReceiver.returnType.toString())
            println(::nullableSuspendCallbackReceiver.returnType.toString())
            println(::extensionReceiver.returnType.toString())
            println(::ordinaryReceiver.returnType.toString())
        }
        """, expected: "(kotlin.Int) -> kotlin.String.() -> kotlin.Unit\n((kotlin.Int) -> kotlin.String)?.() -> kotlin.Unit\nsuspend (kotlin.Int) -> kotlin.String.() -> kotlin.Unit\n(suspend (kotlin.Int) -> kotlin.String)?.() -> kotlin.Unit\nkotlin.String.(kotlin.Int) -> kotlin.Boolean.() -> kotlin.Unit\nkotlin.String.() -> kotlin.Unit\n", mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test
    func precompiledNonGenericTypeOfKeepsItsClassifier() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.KClass
            import kotlin.reflect.typeOf

            class Session

            fun main() {
                val model = typeOf<Session>()
                val text = typeOf<String>()
                println((model.classifier as KClass<*>).qualifiedName)
                println(model.isMarkedNullable)
                println(text.classifier == String::class)
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "Session\nfalse\ntrue\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [
        "regex_split_limit",
        "kuu_635_regex_split_limit",
        "regex_split_validation_boundaries"
    ], JVMSequenceAuditLane.allCases)
    func regexSplitLimitsPreserveValidationMessages(name: String, lane: JVMSequenceAuditLane) throws {
        try runSequenceAuditFixture(name, lane: lane)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func arrayRequireNoNullsMatchesRuntimeParity(mode: EmitMode) throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/array_require_no_nulls.kt"),
            encoding: .utf8
        )

        try runRuntimeParity(source, expected: "[1, 2]\nnull rejected\n", mode: mode)
        
    }
}
#endif
