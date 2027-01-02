@testable import CompilerCore
import Testing

@Suite
struct InlineArgumentBoxingExecutionTests {
    @Test
    func primitiveArgumentsAndReceiversAreBoxed() throws {
        try assertKotlinOutput(
            """
            enum class Color { RED, GREEN }

            @JvmInline
            value class Id(val n: Int)

            inline fun anyParam(x: Any): String = x.toString()
            inline fun nullableParam(x: Any?): String = x.toString()
            inline fun <T> plain(x: T): String = x.toString()
            inline fun <T : Any> bounded(x: T): String = x.toString()
            inline fun <reified T> reifiedCheck(x: T): String {
                val y: Any? = x
                return "" + x.toString() + (y is T) + (y as T)
            }
            inline fun Any?.received(): String = this.toString()
            inline fun <T> apply1(x: T, f: (T) -> T): T = f(x)
            inline fun <T> same(x: T): T = x
            inline fun <T> outer(x: T): String = plain(x) + plain(same(x))

            fun booleans() {
                println(anyParam(true))
                println(nullableParam('A'))
                println(plain(1.5))
                println(bounded(true))
                println(reifiedCheck('B'))
                println(true.received())
            }

            fun main() {
                booleans()
            }
            """,
            moduleName: "InlineArgumentBoxing",
            expected: """
            true
            A
            1.5
            true
            BtrueB
            true

            """
        )
    }

    @Test
    func primitiveArgumentForNumberParameterIsBoxed() throws {
        try assertKotlinOutput(
            """
            inline fun number(x: Number): String = x.toString() + x.toInt()

            fun main() {
                println(number(1.5))
            }
            """,
            moduleName: "InlineNumberArgumentBoxing",
            expected: """
            1.51

            """
        )
    }

    @Test
    func genericResultsKeepTheirPrimitiveValue() throws {
        try assertKotlinOutput(
            """
            enum class Color { RED, GREEN }

            @JvmInline
            value class Id(val n: Int)

            inline fun anyParam(x: Any): String = x.toString()
            inline fun nullableParam(x: Any?): String = x.toString()
            inline fun <T> plain(x: T): String = x.toString()
            inline fun <T : Any> bounded(x: T): String = x.toString()
            inline fun <reified T> reifiedCheck(x: T): String {
                val y: Any? = x
                return "" + x.toString() + (y is T) + (y as T)
            }
            inline fun Any?.received(): String = this.toString()
            inline fun <T> apply1(x: T, f: (T) -> T): T = f(x)
            inline fun <T> same(x: T): T = x
            inline fun <T> outer(x: T): String = plain(x) + plain(same(x))

            fun arithmetic() {
                println(apply1(20) { it + 1 } * 2)
                val n: Int = same(41)
                println(n + 1)
                println(outer('C'))
                println(reifiedCheck(7))
            }

            fun main() {
                arithmetic()
            }
            """,
            moduleName: "InlineGenericResultBoxing",
            expected: """
            42
            42
            CC
            7true7

            """
        )
    }

    @Test
    func nullableAndNominalArgumentsKeepTheirIdentity() throws {
        try assertKotlinOutput(
            """
            enum class Color { RED, GREEN }

            @JvmInline
            value class Id(val n: Int)

            inline fun anyParam(x: Any): String = x.toString()
            inline fun nullableParam(x: Any?): String = x.toString()
            inline fun <T> plain(x: T): String = x.toString()
            inline fun <T : Any> bounded(x: T): String = x.toString()
            inline fun <reified T> reifiedCheck(x: T): String {
                val y: Any? = x
                return "" + x.toString() + (y is T) + (y as T)
            }
            inline fun Any?.received(): String = this.toString()
            inline fun <T> apply1(x: T, f: (T) -> T): T = f(x)
            inline fun <T> same(x: T): T = x
            inline fun <T> outer(x: T): String = plain(x) + plain(same(x))

            fun nominal() {
                val missing: Int? = null
                val present: Int? = 3
                println(nullableParam(missing) + nullableParam(present))
                val low: Long? = Long.MIN_VALUE
                println(nullableParam(low) + plain(low))
                println(anyParam(Color.GREEN) + plain(Color.RED))
                println(anyParam(Id(5)) + plain(Id(6)))
            }

            fun main() {
                nominal()
            }
            """,
            moduleName: "InlineNominalArgumentBoxing",
            expected: """
            null3
            -9223372036854775808-9223372036854775808
            GREENRED
            Id(n=5)Id(n=6)

            """
        )
    }

    @Test
    func primitiveToStringReferencesBoxTheReceiver() throws {
        try assertKotlinOutput(
            """
            fun references() {
                val flag: (Boolean) -> String = Boolean::toString
                val letter: (Char) -> String = Char::toString
                val big: (ULong) -> String = ULong::toString
                val truth = true
                val bound: () -> String = truth::toString
                println(flag(true) + letter('A') + big(ULong.MAX_VALUE) + bound())
                println(listOf(true, false).map(Boolean::toString))
            }

            fun main() {
                references()
            }
            """,
            moduleName: "PrimitiveToStringReference",
            expected: """
            trueA18446744073709551615true
            [true, false]

            """
        )
    }

    @Test
    func unboxedArgumentsKeepTheValueTheyHadAtTheCall() throws {
        try assertKotlinOutput(
            """
            inline fun <T> keep(a: T, g: () -> Unit): T {
                g()
                return a
            }

            fun main() {
                var x = 1
                println(keep(x) { x++ })
                var low = Long.MIN_VALUE
                println(keep(low) { low++ })
                var zero = -0.0
                println(keep(zero) { zero = 1.0 })
                var nan = Double.NaN
                println(keep(nan) { nan = 1.0 })
                var big = 9223372036854775808uL
                println(keep(big) { big++ })
                var flag = true
                println(keep(flag) { flag = false })
                var letter = 'a'
                println(keep(letter) { letter++ })
                var ratio = -1.5f
                println(keep(ratio) { ratio = 0f })
                println(x.toString() + low + zero + nan + big + flag + letter + ratio)
            }
            """,
            moduleName: "InlineArgumentSnapshot",
            expected: """
            1
            -9223372036854775808
            -0.0
            NaN
            9223372036854775808
            true
            a
            -1.5
            2-92233720368547758071.01.09223372036854775809falseb0.0

            """
        )
    }

    @Test
    func templatesHashCodesAndEqualitySeeBoxedArguments() throws {
        try assertKotlinOutput(
            """
            inline fun show(a: Any) = "$a"
            inline fun <T> generic(a: T) = "$a"
            inline fun both(a: Any) = a.toString() + " " + a.hashCode()
            inline fun same(a: Double?, b: Double?) = a == b
            inline fun wrap(a: Any) = listOf(a).toString()

            fun main() {
                println(show(1.5))
                println(generic(1.5))
                println(both('a'))
                println(both(true))
                println(same(0.0, -0.0))
                println(wrap('a'))
                println(wrap(1.5))
            }
            """,
            moduleName: "InlineTemplateArgumentBoxing",
            expected: """
            1.5
            1.5
            a 97
            true 1231
            true
            [a]
            [1.5]

            """
        )
    }

    @Test
    func importedInlineBodiesSeeBoxedArguments() throws {
        try withCompiledLibrary(
            source: """
            package boxing
            inline fun show(a: Any) = "$a"
            inline fun <T> generic(a: T) = "$a"
            inline fun both(a: Any) = a.toString() + " " + a.hashCode()
            inline fun wrap(a: Any) = listOf(a).toString()
            """,
            moduleName: "InlineBoxingLibrary"
        ) { libraryPath in
            try assertKotlinExecutableOutput(
                """
                import boxing.*

                fun main() {
                    println(show(1.5))
                    println(generic(1.5))
                    println(both('a'))
                    println(both(true))
                    println(wrap('a'))
                    println(wrap(1.5))
                }
                """,
                moduleName: "InlineBoxingApp",
                expected: """
                1.5
                1.5
                a 97
                true 1231
                [a]
                [1.5]

                """,
                searchPaths: [libraryPath],
                requireNoDiagnosticErrors: true
            )
        }
    }
}
