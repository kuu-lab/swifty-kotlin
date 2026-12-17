import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func builtinArrayReflection(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(ExperimentalUnsignedTypes::class)
            import kotlin.reflect.full.*
            import kotlin.reflect.KVisibility
            fun main() {
                val size = IntArray::class.memberProperties.first { it.name == "size" }
                println(size.returnType.classifier == Int::class)
                println(size.call(intArrayOf(1, 2, 3)) == 3)
                println(IntArray::class.constructors.size == 2)
                println(IntArray::class.primaryConstructor!!.parameters.single().name == "size")
                println(IntArray::class.primaryConstructor!!.visibility == KVisibility.PUBLIC)
                val array = IntArray::class.primaryConstructor!!.call(4)
                println(array.size == 4)
                println(array[0] == 0)
                val get = IntArray::class.memberFunctions.first { it.name == "get" }
                val set = IntArray::class.memberFunctions.first { it.name == "set" }
                set.call(array, 1, 42)
                println(get.call(array, 1) == 42)
                println(array[1] == 42)
                println(IntArray::class.memberFunctions.any { it.name == "clone" })
                println(IntArray::class.memberFunctions.any { it.name == "iterator" })
                println(IntArray::class.declaredMemberFunctions.none { it.name == "equals" })
                println(UIntArray::class.memberFunctions.any { it.name == "contains" })
                val initialized = IntArray::class.constructors.first { it.parameters.size == 2 }.call(3, { i: Int -> i + 1 })
                println(initialized[2] == 3)
                println(Array<Any>::class.primaryConstructor == null)
                println(Array<Any>::class.constructors.single().parameters.size == 2)
                println(UIntArray::class.memberProperties.any { it.name == "size" })
                val storage = UIntArray::class.memberProperties.first { it.name == "storage" }
                println(storage.visibility == KVisibility.INTERNAL)
                println(storage.returnType.classifier == IntArray::class)
                println(UIntArray::class.constructors.size == 2)
                println(UIntArray::class.primaryConstructor!!.parameters.single().name == "storage")
                println(UIntArray::class.primaryConstructor!!.visibility == KVisibility.INTERNAL)
            }
            """,
            expectedOutput: String(repeating: "true\n", count: 22),
            moduleName: "BuiltinArrayReflection",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func builtinPrimitiveCommonMembers(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.full.*
            import kotlin.reflect.KVisibility
            fun main() {
                val functions = Int::class.memberFunctions
                println(functions.isNotEmpty())
                println(functions.first { it.name == "toString" }.call(42))
                println(functions.first { it.name == "equals" }.call(42, 42))
                println(functions.first { it.name == "equals" }.returnType.classifier == Boolean::class)
                println(Int::class.memberProperties.isEmpty())
                println(Int::class.declaredMemberFunctions.none { it.name == "hashCode" })
                println(Boolean::class.memberFunctions.any { it.name == "hashCode" })
                println(UInt::class.memberFunctions.any { it.name == "toString" })
                val plus = functions.first { it.name == "plus" && it.parameters.last().type.classifier == Int::class }
                println(plus.call(2, 3) == 5)
                println(plus.returnType.classifier == Int::class)
                val constructor = Int::class.primaryConstructor!!
                println(constructor.visibility == KVisibility.PRIVATE)
                println(constructor.parameters.isEmpty())
                println(constructor.returnType.classifier == Int::class)
                val data = UInt::class.memberProperties.first { it.name == "data" }
                println(data.visibility == KVisibility.INTERNAL)
                println(data.returnType.classifier == Int::class)
                println(data.call(4294967295u) == -1)
                val uintConstructor = UInt::class.primaryConstructor!!
                println(uintConstructor.parameters.single().type.classifier == Int::class)
                println(uintConstructor.call(-1) == 4294967295u)
                val longPlus = Long::class.memberFunctions.first { it.name == "plus" && it.parameters.last().type.classifier == Long::class }
                println(longPlus.call(2L, 3L) == 5L)
                val increment = Byte::class.memberFunctions.first { it.name == "inc" }
                println(increment.call(127.toByte()) == (-128).toByte())
                val floatPlus = Float::class.memberFunctions.first { it.name == "plus" && it.parameters.last().type.classifier == Float::class }
                println(floatPlus.call(2.0f, 0.5f) == 2.5f)
                val uintPlus = UInt::class.memberFunctions.first { it.name == "plus" && it.parameters.last().type.classifier == UInt::class }
                println(uintPlus.call(4294967295u, 1u) == 0u)
                println(Boolean::class.memberFunctions.first { it.name == "not" }.call(true) == false)
                println(Char::class.memberFunctions.first { it.name == "inc" }.call('a') == 'b')
            }
            """,
            expectedOutput: "true\n42\n" + String(repeating: "true\n", count: 22),
            moduleName: "BuiltinPrimitiveCommonMembers",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
