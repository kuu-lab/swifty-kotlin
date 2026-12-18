import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func nonValConstructorParametersCapturedByLambdas(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            open class IntBase(val transform: (Int) -> Int)
            class Capturing(offset: Int) : IntBase({ it + offset })
            class Secondary : IntBase {
                constructor(offset: Int) : super({ it + offset })
            }
            class Delegating(val transform: (Int) -> Int) {
                constructor(offset: Int) : this(transform = { it + offset })
            }
            class PropertyInit(offset: Int) {
                val f: (Int) -> Int = { it + offset }
            }
            class InitBlock(offset: Int) {
                val f: (Int) -> Int
                init {
                    f = { it + offset }
                }
            }

            fun main() {
                println(Capturing(3).transform(4))
                println(Secondary(3).transform(4))
                println(Delegating(5).transform(6))
                println(PropertyInit(7).f(8))
                println(InitBlock(9).f(10))
            }
            """,
            expectedOutput: "7\n7\n11\n15\n19\n",
            moduleName: "KConstructorParamLambdaCapture",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func typedConstructorReferences(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            private fun <T> upcast(value: T): T = value
            class Gen<T>(val x: T)
            fun main() {
                val g: (Int) -> Gen<Int> = ::Gen
                println(g(5).x)
                val p: (Int, String) -> Pair<Int, String> = ::Pair
                println(p(1, "a").second)
                val t: (Int, Int, Int) -> Triple<Int, Int, Int> = ::Triple
                println(t(1, 2, 3).third)
                val e: (String) -> IllegalStateException = ::IllegalStateException
                println(e("m").message)
                val ia: (Int) -> IntArray = ::IntArray
                val values = ia(2)
                println(values.size)
                println(values[0])
                values[1] = 7
                println(values[1])
                val erased: Any = values
                println(erased is IntArray)
                println(erased is LongArray)
                try {
                    ia(-1)
                } catch (e: NegativeArraySizeException) {
                    println("negative size")
                }
                val bytes = upcast<(Int) -> ByteArray>(::ByteArray)(2)
                println(bytes.size)
                println(bytes[0])
                val erasedBytes: Any = bytes
                println(erasedBytes is ByteArray)
            }
            """,
            expectedOutput: "5\na\n3\nm\n2\n0\n7\ntrue\nfalse\nnegative size\n2\n0\ntrue\n",
            moduleName: "KUU1276ConstructorReferences",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
