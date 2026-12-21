#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendNegativeZeroMemberCallsTests {

    @Test
    func anyMembersPreserveNullableReceiversAndUserDispatch() throws {
        let source = """
        @JvmInline value class Token(val bits: Long) {
            override fun toString(): String = "token"
        }

        class Custom {
            override fun toString(): String = "custom"
            override fun hashCode(): Int = 123
            override fun equals(other: Any?): Boolean = other is Custom
        }

        fun showFloat(x: Float?): String = x.toString()
        fun showDouble(x: Double?): String = x.toString()
        fun showUnsigned(x: ULong?): String = x.toString()
        fun showToken(x: Token?): String = x.toString()
        fun showAny(x: Any?): String = x.toString()
        fun hashAny(x: Any?): Int = x.hashCode()
        fun <T> showGeneric(x: T): String = x.toString()
        fun <T : Any> hashGeneric(x: T): Int = x.hashCode()
        fun <T : Any> equalGeneric(x: T, other: Any?): Boolean = x.equals(other)

        fun main() {
            println(showFloat(null))
            println(showDouble(null))
            println(showUnsigned(null))
            println(showFloat(-0.0f))
            println(showDouble(-0.0))
            println(showUnsigned(1UL shl 63))
            println(showToken(null))
            println(showAny(null))
            println(hashAny(null))
            println(showToken(Token(Long.MIN_VALUE)))
            val erased: Any = Custom()
            println(showAny(erased))
            println(hashAny(erased))
            println(erased.equals(Custom()))
            println(showGeneric(12))
            println(hashGeneric(12))
            println(equalGeneric(12, 12))
            println(String::class.equals(String::class))
            println(String::class.toString().contains("String"))
            println("string".toString())
        }
        """
        try assertKotlinOutput(
            source, moduleName: "AnyMemberDispatchRepresentations",
            expected: "null\nnull\nnull\n-0.0\n-0.0\n9223372036854775808\nnull\nnull\n0\ntoken\ncustom\n123\ntrue\n12\n12\ntrue\ntrue\ntrue\nstring\n"
        )
    }

}
#endif
