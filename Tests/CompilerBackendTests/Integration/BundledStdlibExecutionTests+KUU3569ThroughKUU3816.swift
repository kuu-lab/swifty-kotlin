@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testKUU3569UseKPropertyLater() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.KProperty

            val properties = HashSet<KProperty<*>>()

            object Delegate {
                operator fun getValue(t: Any?, p: KProperty<*>): String {
                    properties.add(p)
                    return ""
                }

                operator fun setValue(t: Any?, p: KProperty<*>, value: String) {
                    properties.add(p)
                }
            }

            var topLevel: String by Delegate

            object O {
                var member: String by Delegate
                var O.memExt: String by Delegate
            }

            fun main() {
                topLevel
                O.member
                O.memExt
                topLevel = "top"
                O.member = "member"
                O.memExt = "extension"

                val names = ArrayList<String>()
                for (property in HashSet(properties)) {
                    names.add(property.name)
                }
                println(names.joinToString(","))
            }
            """,
            expectedOutput: "topLevel,member,memExt\n",
            moduleName: "KUU3569UseKPropertyLater"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test func kuu3816DefinitelyNonNullTypeOfRendersTypeParameter() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.KType
            import kotlin.reflect.typeOf

            class C<T> {
                fun list(): KType = typeOf<List<T & Any>>()
                fun map(): KType = typeOf<Map<String, T & Any>>()
                fun nullableList(): KType = typeOf<List<T & Any>?>()
            }
            inline fun <reified R> reifiedList(): KType = typeOf<List<R & Any>>()

            fun main() {
                println(C<Any>().list())
                println(C<Any>().map())
                println(C<Any>().nullableList())
                println(reifiedList<String>())
                println(reifiedList<String?>())
            }
            """,
            expectedOutput: """
            kotlin.collections.List<T>
            kotlin.collections.Map<kotlin.String, T>
            kotlin.collections.List<T>?
            kotlin.collections.List<kotlin.String>
            kotlin.collections.List<kotlin.String?>
            """.trimmingCharacters(in: .newlines) + "\n",
            moduleName: "KUU3816DefinitelyNonNullTypeOf",
            allowDefaultStdlibLibrary: true
        )
    }
}
