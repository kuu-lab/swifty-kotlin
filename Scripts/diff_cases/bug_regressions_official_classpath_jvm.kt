// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the explicit official Kotlin classpath contract.
// DIFF_JVM_RUNTIME_PARITY: official-class-with-classpath

import kotlin.text.Charsets
import java.io.ByteArrayInputStream
import java.math.BigDecimal
import java.io.SequenceInputStream
import java.io.StringBufferInputStream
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

private fun caseClassLoaderFromJDK() {
    val loader = java.lang.ClassLoader.getSystemClassLoader()
    val url: java.net.URL? = loader.getResource("java/lang/Object.class")
    println(url != null)
    println(url?.getProtocol())
    val stream = loader.getResourceAsStream("java/lang/Object.class")
    println(stream != null)
    if (stream != null) {
        println(stream.read())
        stream.close()
    }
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

private class QualifiedAutoCloseable : kotlin.AutoCloseable {
    override fun close() { println("qualified") }
}
private fun closeAsKotlinAlias(resource: AutoCloseable) { resource.close() }
private fun closeAsQualifiedAlias(resource: kotlin.AutoCloseable) { resource.close() }
private fun fromJDKAutoCloseable(resource: java.lang.AutoCloseable): kotlin.AutoCloseable = resource
private fun closeNullableAutoCloseable(resource: kotlin.AutoCloseable?) { resource?.close() }
private fun caseKotlinAutoCloseableAlias() {
    closeAsKotlinAlias(QualifiedAutoCloseable())
    closeAsQualifiedAlias(fromJDKAutoCloseable(QualifiedAutoCloseable()))
    closeNullableAutoCloseable(null)
    closeNullableAutoCloseable(AutoCloseable { println("factory") })
}

private class InheritedIOCloseable : java.io.Closeable {
    override fun close() { println("inherited-close") }
}

private fun useAsAutoCloseable(resource: java.io.Closeable): kotlin.AutoCloseable = resource

private fun caseCloseableInheritsAutoCloseable() {
    useAsAutoCloseable(InheritedIOCloseable()).close()
}

private fun caseNumericIncDecOperatorsUseBundledStdlib() {
    println(1.inc())
    println(1.dec())
    println(1L.inc())
    println(1.toByte().inc())
    println(1.toShort().dec())
    println(1.0f.inc())
    println(1.0.dec())
    println(1u.inc())
    println(1uL.dec())
    println(1.toUByte().inc())
    println(1.toUShort().dec())

    val (k, v) = 1 to "a"
    println(k.inc())
    println(v.length)
}

private fun caseIncDecCallableReferencesUseRuntimeFacades() {
    val inc: (Int) -> Int = Int::inc
    val dec: (Long) -> Long = Long::dec
    val charInc: (Char) -> Char = Char::inc
    val charDec: (Char) -> Char = Char::dec
    println(inc(1))
    println(dec(2L))
    println(charInc('a'))
    println(charDec('b'))
}

private fun caseByteArrayInputStreamFromJDK() {
    val buffer = byteArrayOf(1, 2)
    val stream = ByteArrayInputStream(buffer)
    println(stream.available())
    stream.mark(2)
    println(stream.read())
    buffer[1] = 3
    println(stream.read())
    println(stream.read())
    stream.reset()
    println(stream.read())
    stream.close()
    println(stream.read())
    println(ByteArrayInputStream(byteArrayOf()).read())
}

private fun caseCharIncDecOperatorsUseBundledStdlib() {
    println('a'.inc())
    println('a'.dec())
    val c = 'A'
    println(c.inc())
    println(c.dec())
}

private class AutoUseResource(private val failure: Throwable? = null) : AutoCloseable {
    var closed = false
    override fun close() {
        closed = true
        if (failure != null) throw failure
    }
}

private fun returnThroughAutoCloseableUse(resource: AutoUseResource): String {
    resource.use { return if (it.closed) "already closed" else "nonlocal" }
}

private fun caseAutoCloseableUse() {
    val normal = AutoUseResource()
    println(normal.use(block = { it.closed }))
    println(normal.closed)

    val missing: AutoUseResource? = null
    println(missing.use { it == null })
    println(missing?.use { "unexpected" } ?: "safe-skip")

    val returning = AutoUseResource()
    println(returnThroughAutoCloseableUse(returning))
    println(returning.closed)

    val blockFailure = IllegalStateException("block")
    val closeFailure = IllegalArgumentException("close")
    val both = AutoUseResource(closeFailure)
    try {
        both.use { throw blockFailure }
    } catch (failure: Throwable) {
        println(failure === blockFailure && both.closed && failure.suppressed.size == 1 && failure.suppressed[0] === closeFailure)
    }
    try {
        AutoUseResource(closeFailure).use { Unit }
    } catch (failure: Throwable) {
        println(failure === closeFailure)
    }
}

@Suppress("DEPRECATION")
private fun caseSequenceInputStreamFromJDK() {
    val chained = SequenceInputStream(StringBufferInputStream("a"), StringBufferInputStream("b"))
    println(chained.read())
    println(chained.read())
    println(chained.read())
    chained.close()
}

private class QualifiedConsoleReceiver {
    fun println(value: String) { print("member:"); print(value); print("\n") }
}
private class QualifiedConsoleNamespace { val io = QualifiedConsoleReceiver() }
private fun caseQualifiedPackageCalls() {
    kotlin.io.println("qualified")
    kotlin.io.print("abs:")
    println(kotlin.math.abs(-3))
    val kotlin = QualifiedConsoleNamespace()
    kotlin.io.println("shadow")
}

fun main() {
    println("[qualified_package_calls]")
    caseQualifiedPackageCalls()
    println("[sequence_input_stream_from_jdk]")
    caseSequenceInputStreamFromJDK()
    println("[jvm_auto_closeable_use]")
    caseAutoCloseableUse()
    println("[java_closeable_inherits_auto_closeable]")
    caseCloseableInheritsAutoCloseable()
    println("[kotlin_auto_closeable_alias]")
    caseKotlinAutoCloseableAlias()
    println("[big_decimal_alias_and_reference]")
    caseBigDecimalAliasAndReference()
    println("[type_cast_exception]")
    caseTypeCastException()
    println("[string_to_byte_array_charset]")
    caseStringToByteArrayWithCharset()
    check(rowsStringToByteArrayWithCharset == listOf("[-61, -87]", "[-23]"))
    println("[numeric_inc_dec_operators_use_bundled_stdlib]")
    caseNumericIncDecOperatorsUseBundledStdlib()
    println("[inc_dec_callable_references_use_runtime_facades]")
    caseIncDecCallableReferencesUseRuntimeFacades()
    println("[byte_array_input_stream_from_jdk]")
    caseByteArrayInputStreamFromJDK()
    println("[char_inc_dec_operators_use_bundled_stdlib]")
    caseCharIncDecOperatorsUseBundledStdlib()
    println("[class_loader_from_jdk]")
    caseClassLoaderFromJDK()
}
