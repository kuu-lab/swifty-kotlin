// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: standalone-class
// The language_core suite declares fun Char.code() and a zero-argument Int.invoke.
// Keep these property-value and implicit-receiver cases isolated from those functions.

private var standaloneOutput = ""

private fun observeCaseFragment(value: Any?) {
    val text = value.toString()
    standaloneOutput += text
    print(text)
}

private fun observeCaseLine(value: Any?) {
    observeCaseFragment(value.toString() + "\n")
}

operator fun Int.invoke(delta: Int = 20): Int { observeCaseFragment("I"); return this + delta }
fun readCharForPropertyInvoke(): Char { observeCaseFragment("R"); return 'a' }
fun readCharInvocationArgument(): Int { observeCaseFragment("A"); return 3 }
class Callbacks { val callback: () -> Int = { 7 } }
private fun caseCharCodePropertyValuesInvokeAfterOneReceiverRead() {
    observeCaseLine('a'.code())
    observeCaseLine(readCharForPropertyInvoke().code(readCharInvocationArgument()))
    val present: Char? = 'b'
    val absent: Char? = null
    observeCaseLine(present?.code()); observeCaseLine(absent?.code(readCharInvocationArgument()))
    observeCaseLine(('a'.code)())
    observeCaseLine(Callbacks().callback())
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
    println("[char_code_property_values_invoke_after_one_receiver_read]")
    standaloneOutput = ""
    caseCharCodePropertyValuesInvokeAfterOneReceiverRead()
    if (!standaloneOutput.equals("I117\nRAI100\nI118\nnull\nI117\n7\n")) throw IllegalStateException("Unexpected char_code_property_values_invoke_after_one_receiver_read output")
    println("[implicit_char_code_properties_use_their_bound_receivers]")
    standaloneOutput = ""
    caseImplicitCharCodePropertiesUseTheirBoundReceivers()
    if (!standaloneOutput.equals("99\n97\n97\n97\n122\n7\n997\n42\n120\nC97\n97\nnull\n65535\n0\n55357\n")) throw IllegalStateException("Unexpected implicit_char_code_properties_use_their_bound_receivers output")
}
