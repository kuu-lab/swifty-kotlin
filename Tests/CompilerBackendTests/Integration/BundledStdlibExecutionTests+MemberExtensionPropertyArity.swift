import Testing

extension BundledStdlibExecutionTests {
    @Test
    func memberExtensionPropertyReflectsMutableArity() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.full.*
            import kotlin.reflect.*

            class C(val c1: Int, var c2: String) {
                var String.extVar: Int
                    get() = length
                    set(value) {}
                val String.extVal: Int
                    get() = length
            }

            fun main() {
                val e = C::class.memberProperties.first { it.name == "extVar" }
                println(e is KMutableProperty2<*, *, *>)
                println(e is KMutableProperty<*>)
                println(e is KMutableProperty1<*, *>)
                println(e is KProperty<*>)
                val ev = C::class.memberProperties.first { it.name == "extVal" }
                println(ev is KMutableProperty<*>)
                println(ev is KProperty2<*, *, *>)
                println(ev is KProperty1<*, *>)
            }
            """,
            expectedOutput: "true\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\n",
            moduleName: "MemberExtensionPropertyReflectsMutableArity",
            allowDefaultStdlibLibrary: true
        )
    }
}
