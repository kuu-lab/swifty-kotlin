#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    private func assertPrimitiveMemberReceiverCarriers(classpath: String, own: Bool) throws {
        try withWorkspace { root in
            let source = """
            fun charText(value: Char): String = value.toString()
            fun intText(value: Int): String = value.toString()
            fun longText(value: Long): String = value.toString()
            fun floatText(value: Float): String = value.toString()
            fun doubleText(value: Double): String = value.toString()
            fun booleanText(value: Boolean): String = value.toString()
            fun byteText(value: Byte): String = value.toString()
            fun shortText(value: Short): String = value.toString()
            fun uintText(value: UInt): String = value.toString()
            fun ulongText(value: ULong): String = value.toString()
            fun nullableText(value: Char?): String? = value?.toString()
            fun boxedText(value: Any): String = value.toString()
            open class Label {
                open fun render(prefix: String = "default"): String = prefix
                override fun toString(): String = "label"
            }
            class Child : Label() {
                override fun render(prefix: String): String = super.render(prefix) + ":child"
            }
            fun Char.decorate(suffix: String): String = charText(this) + suffix
            var evaluations = 0
            fun nextChar(): Char { evaluations += 1; return 'Z' }
            fun charHash(x: Char): Int = x.hashCode()
            fun intHash(x: Int): Int = x.hashCode()
            fun longHash(x: Long): Int = x.hashCode()
            fun boolHash(x: Boolean): Int = x.hashCode()
            fun charEq(x: Char, y: Any?): Boolean = x.equals(y)
            fun intEq(x: Int, y: Any?): Boolean = x.equals(y)
            fun cmp(x: Char, y: Char): Int = x.compareTo(y)
            fun cmpInt(x: Int, y: Int): Int = x.compareTo(y)
            var argumentEvaluations = 0
            fun nextArgument(): Any { argumentEvaluations += 1; return 'Q' }
            fun safeEq(x: Char?): Boolean? = x?.equals(nextArgument())
            fun main() {
                println(charText('Q'))
                println(intText(-19)); println(longText(4294967296L))
                println(floatText(1.25f)); println(doubleText(-0.0))
                println(booleanText(false)); println(byteText(-4)); println(shortText(-302))
                println(uintText(4294967295u)); println(ulongText(18446744073709551615uL))
                println(nullableText('N')); println(nullableText(null))
                println(boxedText('C')); println(boxedText(Label()))
                println(Child().render()); println('X'.decorate("!"))
                println(nextChar().toString()); println(evaluations)
                println(charHash('Q')); println(intHash(-19))
                println(longHash(4294967296L)); println(boolHash(false))
                println(charEq('Q', 'Q')); println(charEq('Q', 'R')); println(charEq('Q', 81))
                println(intEq(7, 7)); println(intEq(7, 7L)); println(intEq(7, null))
                println(cmp('A', 'C') < 0); println(cmpInt(2, 3) < 0)
                println(safeEq(null)); println(argumentEvaluations)
                println(safeEq('Q')); println(argumentEvaluations)
                \(own ? "println(\"queen\".capitalize())" : "")
            }
            """
            let compiled = try compile(source, root: root, mode: .jvmClass,
                                       classpath: classpath.components(separatedBy: ":"))
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let classes = root.appendingPathComponent("classes")
            let execution = try java(["-cp", classes.path + ":" + classpath, "HelloKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stderr.isEmpty)
            let expected = [
                "Q", "-19", "4294967296", "1.25", "-0.0", "false", "-4", "-302",
                "4294967295", "18446744073709551615", "N", "null", "C", "label",
                "default:child", "X!", "Z", "1",
                "81", "-19", "1", "1237", "true", "false", "false", "true", "false", "false",
                "true", "true", "null", "0", "true", "1",
            ] + (own ? ["Queen"] : [])
            #expect(execution.stdout == expected.joined(separator: "\n") + "\n")
        }
    }

    @Test
    func primitiveMemberReceiversVerifyWithOfficialRuntime() throws {
        try assertPrimitiveMemberReceiverCarriers(classpath: m11Runtime(), own: false)
    }

    @Test
    func primitiveMemberReceiversVerifyWithOwnRuntime() throws {
        try assertPrimitiveMemberReceiverCarriers(classpath: ownStdlibLibrary().path, own: true)
    }
}
#endif
