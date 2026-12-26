import Testing

extension BundledStdlibExecutionTests {
    @Test
    func classLiteralQualifiedNames() throws {
        try compileAndRunKotlin(
            """
            package reflectionnames
            import kotlin.reflect.KClass
            import kotlin.reflect.typeOf
            class Outer { class Inner }
            class RuntimeException
            object Named
            class Holder { companion object }
            class Adder : Function2<Int, Int, Int> {
                override fun invoke(a: Int, b: Int): Int = a + b
            }
            @OptIn(ExperimentalStdlibApi::class)
            fun main() {
                val exception = kotlin.RuntimeException::class
                val list = List::class
                val ints = IntArray::class
                val pair = Pair::class
                val nothing = Nothing::class
                println(exception.qualifiedName)
                println(list.qualifiedName)
                println(ints.qualifiedName)
                println(pair.qualifiedName)
                println(nothing.qualifiedName)
                println(nothing.simpleName)
                println(String::class.qualifiedName)
                println(Int::class.qualifiedName)
                println(Unit::class.qualifiedName)
                println(Outer.Inner::class.qualifiedName)
                println(Map.Entry::class.qualifiedName)
                println(Array<Int>::class.qualifiedName)
                println(Array<Int>::class.simpleName)
                println(Array<Array<String>>::class.qualifiedName)
                println(RuntimeException::class.qualifiedName)
                println((typeOf<Unit>().classifier as KClass<*>).qualifiedName)
                println(Named::class.qualifiedName)
                println(Holder.Companion::class.qualifiedName)
                class Local
                val anonymous = object {}
                println(Local::class.qualifiedName)
                println(anonymous::class.qualifiedName)
                // KUU-3811: FunctionN classifiers report the flat
                // `kotlin.FunctionN` name like Kotlin/JVM, not the internal
                // `kotlin.Function.FunctionN` nesting.
                println(Function0::class.qualifiedName)
                println(Function5::class.qualifiedName)
                println(Function5::class.simpleName)
                println(Adder::class.supertypes)
                println(Adder::class.supertypes.first().classifier == Function2::class)
                println((typeOf<Function2<Int, Int, Int>>().classifier as KClass<*>).qualifiedName)
            }
            """,
            expectedOutput: """
            java.lang.RuntimeException
            kotlin.collections.List
            kotlin.IntArray
            kotlin.Pair
            java.lang.Void
            Void
            kotlin.String
            kotlin.Int
            kotlin.Unit
            reflectionnames.Outer.Inner
            kotlin.collections.Map.Entry
            kotlin.Array
            Array
            kotlin.Array
            reflectionnames.RuntimeException
            kotlin.Unit
            reflectionnames.Named
            reflectionnames.Holder.Companion
            null
            null
            kotlin.Function0
            kotlin.Function5
            Function5
            [(kotlin.Int, kotlin.Int) -> kotlin.Int, kotlin.Any]
            true
            kotlin.Function2
            """ + "\n",
            moduleName: "KUU1303KClassNames",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func supertypeClassifierQualifiedName() throws {
        try compileAndRunKotlin(
            """
            package reflectsupertypes
            import kotlin.reflect.KClass
            open class Base
            class Child : Base()
            fun main() {
                val stdlib = Number::class.supertypes[1].classifier as KClass<*>
                println(stdlib.qualifiedName)
                println(stdlib.simpleName)
                val user = Child::class.supertypes[0].classifier as KClass<*>
                println(user.qualifiedName)
                println(user.simpleName)
            }
            """,
            expectedOutput: """
            java.io.Serializable
            Serializable
            reflectsupertypes.Base
            Base
            """ + "\n",
            moduleName: "SupertypeClassifierQualifiedName",
            allowDefaultStdlibLibrary: true
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func samWrapperBoundClassLiteralsShareClassIdentity() throws {
        try compileAndRunKotlin(
            """
            fun interface SAM { fun run() }
            fun interface Other { fun go() }

            fun target(): Unit {}

            fun main() {
                val class1 = (SAM({}) as Any)::class
                val class2 = (SAM({}) as Any)::class
                println(class1 == class2)
                println(class1.simpleName)
                val f = { }
                println((SAM(f) as Any)::class == class1)
                println((SAM(::target) as Any)::class == class1)
                var x = 1
                println((SAM({ x += 1 }) as Any)::class == class1)
                println((Other({}) as Any)::class == class1)
                println(class1 == SAM::class)
                println((SAM({}) as Any) is SAM)
            }
            """,
            expectedOutput: "true\nkk_sam_wrapper_class$SAM\ntrue\ntrue\ntrue\nfalse\nfalse\ntrue\n",
            moduleName: "KUU3227SamWrapperClassIdentity",
            allowDefaultStdlibLibrary: true
        )
    }

}
