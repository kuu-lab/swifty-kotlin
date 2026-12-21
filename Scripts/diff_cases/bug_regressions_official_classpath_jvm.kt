// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the explicit official Kotlin classpath contract.
// DIFF_JVM_RUNTIME_PARITY: official-class-with-classpath

import kotlin.text.Charsets
import java.math.BigDecimal
import kotlin.text.toBigDecimal as parseDecimal

fun String.toBigDecimal(): BigDecimal = BigDecimal("7")


private val rowsBigDecimalAliasAndReference = mutableListOf<String>()
private fun <T> observeBigDecimalAliasAndReference(value: T) {
    val text = value.toString()
    rowsBigDecimalAliasAndReference.add(text)
    println(text)
}

private fun caseBigDecimalAliasAndReference() {
    observeBigDecimalAliasAndReference("1.5".parseDecimal().toString())
    observeBigDecimalAliasAndReference("42".toBigDecimal().toString())
    val reference: (String) -> BigDecimal = String::parseDecimal
    observeBigDecimalAliasAndReference(reference("1.4").toString())
    try {
        observeBigDecimalAliasAndReference((reference as kotlin.reflect.KFunction<BigDecimal>).call("0.5").toString())
    } catch (error: Throwable) {
        observeBigDecimalAliasAndReference(error::class.simpleName)
    }
    check(rowsBigDecimalAliasAndReference == listOf("1.5", "7", "1.4", "IllegalCallableAccessException"))
}

private val rowsTypeCastException = mutableListOf<String>()
private fun <T> observeTypeCastException(value: T) {
    val text = value.toString()
    rowsTypeCastException.add(text)
    println(text)
}

private fun caseTypeCastException() {
    try {
        throw TypeCastException("bad type cast")
    } catch (e: TypeCastException) {
        observeTypeCastException(e.message)
    }

    observeTypeCastException(TypeCastException().message)
    val t: Throwable = TypeCastException("cast")
    observeTypeCastException(t is ClassCastException)
    observeTypeCastException(t is TypeCastException)
    val c = t as ClassCastException
    observeTypeCastException(c.message)
    check(rowsTypeCastException == listOf("bad type cast", "null", "true", "true", "cast"))
}

private val rowsStringToByteArrayWithCharset = mutableListOf<String>()
private fun <T> observeStringToByteArrayWithCharset(value: T) {
    val text = value.toString()
    rowsStringToByteArrayWithCharset.add(text)
    println(text)
}

private fun caseStringToByteArrayWithCharset() {
    observeStringToByteArrayWithCharset("é".toByteArray(Charsets.UTF_8).contentToString())
    observeStringToByteArrayWithCharset("é".toByteArray(Charsets.ISO_8859_1).contentToString())
}

private val rowsNumericIncDecOperators = mutableListOf<String>()
private fun <T> observeNumericIncDecOperators(value: T) {
    val text = value.toString()
    rowsNumericIncDecOperators.add(text)
    println(text)
}

private fun caseNumericIncDecOperators() {
    observeNumericIncDecOperators(1.inc())
    observeNumericIncDecOperators(1.dec())
    observeNumericIncDecOperators(1L.inc())
    observeNumericIncDecOperators(1.toByte().inc())
    observeNumericIncDecOperators(1.toShort().dec())
    observeNumericIncDecOperators(1.0f.inc())
    observeNumericIncDecOperators(1.0.dec())
    observeNumericIncDecOperators(1u.inc())
    observeNumericIncDecOperators(1uL.dec())
    observeNumericIncDecOperators(1.toUByte().inc())
    observeNumericIncDecOperators(1.toUShort().dec())

    val (k, v) = 1 to "a"
    observeNumericIncDecOperators(k.inc())
    observeNumericIncDecOperators(v.length)
}

private val rowsIncDecCallableReferences = mutableListOf<String>()
private fun <T> observeIncDecCallableReferences(value: T) {
    val text = value.toString()
    rowsIncDecCallableReferences.add(text)
    println(text)
}

private fun caseIncDecCallableReferences() {
    val inc: (Int) -> Int = Int::inc
    val dec: (Long) -> Long = Long::dec
    val charInc: (Char) -> Char = Char::inc
    val charDec: (Char) -> Char = Char::dec
    observeIncDecCallableReferences(inc(1))
    observeIncDecCallableReferences(dec(2L))
    observeIncDecCallableReferences(charInc('a'))
    observeIncDecCallableReferences(charDec('b'))
}

private val rowsCharIncDecOperators = mutableListOf<String>()
private fun <T> observeCharIncDecOperators(value: T) {
    val text = value.toString()
    rowsCharIncDecOperators.add(text)
    println(text)
}

private fun caseCharIncDecOperators() {
    observeCharIncDecOperators('a'.inc())
    observeCharIncDecOperators('a'.dec())
    val c = 'A'
    observeCharIncDecOperators(c.inc())
    observeCharIncDecOperators(c.dec())
}

fun main() {
    println("[big_decimal_alias_and_reference]")
    caseBigDecimalAliasAndReference()
    println("[type_cast_exception]")
    caseTypeCastException()
    println("[string_to_byte_array_charset]")
    caseStringToByteArrayWithCharset()
    check(rowsStringToByteArrayWithCharset == listOf("[-61, -87]", "[-23]"))
    println("[numeric_inc_dec_operators]")
    caseNumericIncDecOperators()
    check(rowsNumericIncDecOperators == listOf("2", "0", "2", "2", "0", "2.0", "0.0", "2", "0", "2", "0", "2", "1"))
    println("[inc_dec_callable_references]")
    caseIncDecCallableReferences()
    check(rowsIncDecCallableReferences == listOf("2", "1", "b", "a"))
    println("[char_inc_dec_operators]")
    caseCharIncDecOperators()
    check(rowsCharIncDecOperators == listOf("b", "`", "B", "@"))
}
