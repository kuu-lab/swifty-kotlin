#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendKClassExplicitEqualityTests {
    @Test func explicitEqualsMatchesEqualityForRuntimeClassHandles() throws {
        try assertKotlinOutput(
            """
            import kotlin.reflect.KClass

            fun main() {
                val a: KClass<String> = String::class
                val b: KClass<*> = String::class
                val erased: Any = a
                println(String::class.equals(String::class))
                println(a.equals(b))
                println(a == b)
                println(erased.equals(b))
                println(a.equals(Int::class))
                println(a.equals(null))
                println(a.equals("String"))
            }
            """,
            moduleName: "KClassExplicitEquality",
            expected: "true\ntrue\ntrue\ntrue\nfalse\nfalse\nfalse\n"
        )
    }
}
#endif
