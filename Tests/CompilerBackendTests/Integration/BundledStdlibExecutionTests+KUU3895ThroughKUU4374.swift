@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test func kuu3895TypeOfNothingRendersKotlinName() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.KClass
            import kotlin.reflect.typeOf
            import kotlin.reflect.full.starProjectedType

            fun main() {
                println(typeOf<Nothing?>())
                println(typeOf<List<Nothing>>())
                println(typeOf<List<Nothing?>>())
                println(typeOf<Map<String, Nothing>>())
                val classifier = typeOf<List<Nothing>>().arguments[0].type!!.classifier as KClass<*>
                println(classifier)
                println(classifier.qualifiedName)
                println(classifier.simpleName)
                println(classifier == Nothing::class)
                println(Nothing::class)
                println(Nothing::class.qualifiedName)
                println(Nothing::class.simpleName)
                println(Nothing::class.starProjectedType)
                println(kotlin.RuntimeException::class)
                println(typeOf<List<java.lang.Void?>>())
            }
            """,
            expectedOutput: """
            kotlin.Nothing?
            kotlin.collections.List<kotlin.Nothing>
            kotlin.collections.List<kotlin.Nothing?>
            kotlin.collections.Map<kotlin.String, kotlin.Nothing>
            class java.lang.Void
            java.lang.Void
            Void
            true
            class java.lang.Void
            java.lang.Void
            Void
            java.lang.Void
            class java.lang.RuntimeException
            kotlin.collections.List<java.lang.Void?>
            """.trimmingCharacters(in: .newlines) + "\n",
            moduleName: "KUU3895TypeOfNothing",
            allowDefaultStdlibLibrary: true
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testKUU4043VarargArrayToMap() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_4043_vararg_array_tomap.kt", file: #filePath),
            expectedOutput: """
                {a=1}
                {a=1, b=2}
                {}
                {x=3, y=4}
                {x=3, y=4}
                {z=5}
                {k=9}
                {l=8}
                {a=2}
                {x=3, y=4}
                {}
                true
                {seed=-1, x=3, y=4}
                {x=3, y=4}

                """,
            moduleName: "KUU4043VarargArrayToMap",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test func constructorReflectionToStringRendersJvmSignature() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.full.*

            class C(val x: Int) {
                fun df(a: Int): Int = a + x
            }

            fun main() {
                println(C::class.primaryConstructor)
                println(C::class.constructors)
                println(C::x.toString())
                println(C::class.constructors.first().name)
                println(C::df)
            }
            """,
            expectedOutput: """
            fun `<init>`(kotlin.Int): C
            [fun `<init>`(kotlin.Int): C]
            val C.x: kotlin.Int
            <init>
            fun C.df(kotlin.Int): kotlin.Int
            """.trimmingCharacters(in: .newlines) + "\n",
            moduleName: "KUU4374ConstructorToString",
            allowDefaultStdlibLibrary: true
        )
    }
}
