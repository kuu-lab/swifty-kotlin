// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: standalone-class
// These cases have source-scoped Char extensions. The property-call witness
// in language_core_standalone_class_jvm.kt must not see fun Char.code().

private var standaloneOutput = ""

private fun observeCaseFragment(value: Any?) {
    val text = value.toString()
    standaloneOutput += text
    print(text)
}

private fun observeCaseLine(value: Any?) {
    observeCaseFragment(value.toString() + "\n")
}

fun Char.code(): Int { observeCaseFragment("F"); return this.code + 10 }
operator fun Int.invoke(): Int = this + 1000
fun Char.implicit(): Int = code()
fun Char.category(): Int = 20
fun Char.directionality(): Int = 30
fun readCharForUserExtension(): Char { observeCaseFragment("R"); return 'a' }
private fun caseCharPropertyNamesPreserveUserExtensionInvocations() {
    observeCaseLine('a'.code())
    observeCaseLine('a'.code)
    observeCaseLine(readCharForUserExtension().code())
    val present: Char? = 'b'
    val absent: Char? = null
    observeCaseLine(present?.code()); observeCaseLine(absent?.code())
    observeCaseLine('a'.category()); observeCaseLine('a'.directionality())
    observeCaseLine('a'.implicit())
}

operator fun Char.plus(s: String): Int = code + s.length
class Other
fun withOther(block: Other.() -> Int): Int = Other().block()
fun withChar(value: Char, block: Char.() -> Int): Int = value.block()
fun Char.read(): Int = code
fun Char.explicit(): Int = this.code
fun Char.outer(): Int = withOther { code }
fun Char.inner(): Int = withChar('z') { code }
fun Char.shadowed(): Int { val code = 7; return code }
fun Char.captured(): () -> Int = { code }
class Holder(val code: Int) {
    fun Char.total(): Int = code + this@Holder.code
    fun run(): Int = 'a'.total()
}
class Named(val code: Int) { fun read(): Int = code }
fun readCharForImplicitProperty(): Char { observeCaseFragment("C"); return 'a' }
private fun caseImplicitCharCodePropertiesUseTheirBoundReceivers() {
    observeCaseLine('a'.plus("bc"))
    observeCaseLine('a'.read()); observeCaseLine('a'.explicit())
    observeCaseLine('a'.outer()); observeCaseLine('a'.inner()); observeCaseLine('a'.shadowed())
    observeCaseLine(Holder(900).run()); observeCaseLine(Named(42).read())
    observeCaseLine('x'.captured()()); observeCaseLine(readCharForImplicitProperty().read())
    val present: Char? = 'a'
    val absent: Char? = null
    observeCaseLine(present?.read()); observeCaseLine(absent?.read())
    observeCaseLine('\uffff'.read()); observeCaseLine('\u0000'.read()); observeCaseLine('\ud83d'.read())
}

fun main() {
    println("[char_property_names_preserve_user_extension_invocations]")
    standaloneOutput = ""
    caseCharPropertyNamesPreserveUserExtensionInvocations()
    if (!standaloneOutput.equals("F107\n97\nRF107\nF108\nnull\n20\n30\nF107\n")) throw IllegalStateException("Unexpected char_property_names_preserve_user_extension_invocations output")
    println("[implicit_char_code_properties_use_their_bound_receivers]")
    standaloneOutput = ""
    caseImplicitCharCodePropertiesUseTheirBoundReceivers()
    if (!standaloneOutput.equals("99\n97\n97\n97\n122\n7\n997\n42\n120\nC97\n97\nnull\n65535\n0\n55357\n")) throw IllegalStateException("Unexpected implicit_char_code_properties_use_their_bound_receivers output")
}
