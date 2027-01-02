import java.io.Reader
import java.io.BufferedReader
import java.lang.IllegalArgumentException as JavaIllegalArgumentException
import java.lang.IllegalArgumentException
import java.security.MessageDigest
import java.security.NoSuchAlgorithmException
import java.util.NoSuchElementException
import java.util.NoSuchElementException as JavaNoSuchElementException

import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReferenceArray
import java.util.ArrayList
import java.util.Collections
import java.util.Comparator
import java.util.UUID
import kotlin.uuid.Uuid
import kotlin.uuid.toKotlinUuid
import kotlin.uuid.getUuid
import kotlin.uuid.putUuid
import java.nio.ByteBuffer
import java.nio.CharBuffer
import kotlin.reflect.KClass

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
private fun caseBufferedWriterIdempotentFactory() {
    val source: java.io.Writer = java.io.StringWriter()
    val buffered = source.buffered(2)
    println(buffered === source)
    println(buffered.buffered(0) === buffered)
    println(buffered.buffered(-1) === buffered)
    println(buffered.buffered() === buffered)
    try { source.buffered(0); println("accepted") }
    catch (_: IllegalArgumentException) { println("invalid") }
    buffered.write("abc")
    buffered.flush()
    println(source.toString())
}

private fun caseUuidParseDiagnostics() {
    val validHex = "550E8400E29B41D4A716446655440000"
    val validDash = "550E8400-E29B-41D4-A716-446655440000"
    println(Uuid.parse(validHex))
    println(Uuid.parseHex(validHex))
    println(Uuid.parseHexDash(validDash))
    val inputs = listOf(
        "", "short", "x".repeat(65),
        "g50E8400E29B41D4A71644665544000z",
        "g50E8400+E29B-41D4-A716-446655440000",
        "550E8400+E29B-41D4-A716-446655440000",
        "550E8400-E29B-41D4-A716-44665544000z",
        "５50E8400E29B41D4A716446655440000",
        validHex, validDash
    )
    for (input in inputs) {
        try {
            println(Uuid.parse(input))
        } catch (e: IllegalArgumentException) {
            println(e.message)
        }
        try {
            println(Uuid.parseHex(input))
        } catch (e: IllegalArgumentException) {
            println(e.message)
        }
        try {
            println(Uuid.parseHexDash(input))
        } catch (e: IllegalArgumentException) {
            println(e.message)
        }
        println(Uuid.parseOrNull(input))
        println(Uuid.parseHexOrNull(input))
        println(Uuid.parseHexDashOrNull(input))
    }
}

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
private fun caseMigratedJavaUuidToKotlinUuidPreservesBothHalvesAndNil() {
    val high = UUID(Long.MIN_VALUE, -1L).toKotlinUuid()
    val low = UUID(0x0102030405060708L, Long.MIN_VALUE).toKotlinUuid()
    val nil = UUID(0L, 0L).toKotlinUuid()
    println(high.toHexString())
    println(low.toHexString())
    println(nil == Uuid.NIL)
}

private fun casePeriodBetweenReverseMonth() {
    val start = java.time.LocalDate.of(2023, 4, 29)
    val end = java.time.LocalDate.of(2023, 1, 31)
    println(java.time.Period.between(start, end).toString())
    println(java.time.Period.between(end, start).toString())
    println(java.time.Period.between(java.time.LocalDate.of(2024, 4, 30), java.time.LocalDate.of(2024, 1, 31)).toString())
    println(java.time.Period.between(java.time.LocalDate.of(2024, 3, 1), java.time.LocalDate.of(2024, 2, 29)).toString())
    println(java.time.Period.between(java.time.LocalDate.of(-1, 4, 29), java.time.LocalDate.of(-1, 1, 31)).toString())
    println(java.time.Period.between(java.time.LocalDate.of(999_999_999, 12, 31), java.time.LocalDate.of(-999_999_999, 1, 1)).toString())
    println(java.time.Period.between(start, start).toString())
}

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
private fun caseMigratedUuidAtReadsNilUuidFromByteBuffer() {
    val nilBytes = Uuid.NIL.toByteArray()
    val buf = ByteBuffer.wrap(nilBytes)
    val readback = buf.getUuid(0)
    println(readback.toString())
}

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
private fun caseMigratedUuidPutUuidRoundTripPreservesValue() {
    val original = Uuid.fromLongs(0L, 1L)
    val buf = ByteBuffer.wrap(Uuid.NIL.toByteArray())
    buf.putUuid(0, original)
    val readback = buf.getUuid(0)
    println(readback.toString())
}

@OptIn(kotlin.uuid.ExperimentalUuidApi::class, ExperimentalUnsignedTypes::class)
private fun caseUuidByteArraySizeDiagnostics() {
    for (size in listOf(0, 1, 15, 16, 17, 31, 32, 33, 65)) {
        val bytes = ByteArray(size) { (it * 37 + 128).toByte() }
        val unsigned = bytes.asUByteArray()
        try {
            println(Uuid.fromByteArray(bytes))
        } catch (e: IllegalArgumentException) {
            println(e.message)
        }
        try {
            println(Uuid.fromUByteArray(unsigned))
        } catch (e: IllegalArgumentException) {
            println(e.message)
        }
    }
}

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
private fun caseMigratedUuidPutUuidOverwritesBuffer() {
    val uuid = Uuid.fromLongs(0x0102030405060708L, 0x090a0b0c0d0e0f10L)
    val buf = ByteBuffer.wrap(Uuid.NIL.toByteArray())
    buf.putUuid(0, uuid)
    println(buf.get(0))
    println(buf.get(15))
    val readback = buf.getUuid(0)
    println(readback.toString())
}

private fun caseInputStreamCopyToDefaults() {
    val input = "abc".byteInputStream()
    val output = java.io.ByteArrayOutputStream()
    println(input.copyTo(output))
    println(output.toByteArray().decodeToString())
    println(input.read())
    val sizedOutput = java.io.ByteArrayOutputStream()
    println("xyz".byteInputStream().copyTo(out = sizedOutput, bufferSize = 2))
    println(sizedOutput.toByteArray().decodeToString())
    println("".byteInputStream().copyTo(java.io.ByteArrayOutputStream()))
}

private fun caseScannerLineAndTokenEof() {
    for (fromStream in listOf(false, true)) {
        val text = "alpha\r\nbeta\nlast"
        val lines = if (fromStream) java.util.Scanner(java.io.ByteArrayInputStream(text.encodeToByteArray())) else java.util.Scanner(text)
        println("${lines.hasNextLine()}:${lines.hasNextLine()}:${lines.nextLine()}")
        println("${lines.nextLine()}:${lines.nextLine()}:${lines.hasNextLine()}")
        try { lines.nextLine(); println("unexpected") } catch (_: NoSuchElementException) { println("line EOF") }
        lines.close()
        try { lines.hasNextLine(); println("unexpected") } catch (_: IllegalStateException) { println("closed") }

        val input = "a,,b,c,,"
        val tokens = if (fromStream) java.util.Scanner(java.io.ByteArrayInputStream(input.encodeToByteArray())) else java.util.Scanner(input)
        tokens.useDelimiter(",+")
        println("${tokens.hasNext("a")}:${tokens.next("a")}:${tokens.next()}:${tokens.next()}:${tokens.hasNext()}")
        try { tokens.next(); println("unexpected") } catch (_: NoSuchElementException) { println("token EOF") }
        tokens.close()
        val empty = if (fromStream) java.util.Scanner(java.io.ByteArrayInputStream(byteArrayOf())) else java.util.Scanner("")
        println("${empty.hasNextLine()}:${empty.hasNext()}")
        empty.close()
    }
}

private class AtomicArrayBoundsToken(val value: Int)
private fun caseJavaAtomicReferenceArrayCheckedBounds() {
    println("[java_atomic_reference_array_bounds]")
    val a = AtomicReferenceArray<AtomicArrayBoundsToken>(1)
    val token = AtomicArrayBoundsToken(7)
    a[0] = token
    val replacement = AtomicArrayBoundsToken(9)
    var calls = 0
    val lower = -1
    try { a[lower]; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a[lower] = replacement; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndSet(lower, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.compareAndSet(lower, token, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.weakCompareAndSet(lower, token, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.lazySet(lower, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndUpdate(lower) { calls++; replacement }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.updateAndGet(lower) { calls++; replacement }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndAccumulate(lower, replacement) { old, x -> calls++; x }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.accumulateAndGet(lower, replacement) { old, x -> calls++; x }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    val upper = 1
    try { a[upper]; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a[upper] = replacement; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndSet(upper, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.compareAndSet(upper, token, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.weakCompareAndSet(upper, token, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.lazySet(upper, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndUpdate(upper) { calls++; replacement }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.updateAndGet(upper) { calls++; replacement }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndAccumulate(upper, replacement) { old, x -> calls++; x }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.accumulateAndGet(upper, replacement) { old, x -> calls++; x }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    println(calls)
    println(a[0] === token)
}

private fun <T> javaAtomicArrayUpdate(a: AtomicReferenceArray<T>, value: T?): T? =
    a.getAndUpdate(0, { value })
private fun caseJavaAtomicReferenceArrayUpdates() {
    println("[java_atomic_reference_array_updates]")
    val a = AtomicReferenceArray<AtomicArrayBoundsToken>(2)
    val first = AtomicArrayBoundsToken(1)
    val next = AtomicArrayBoundsToken(2)
    val forced = AtomicArrayBoundsToken(3)
    println(javaAtomicArrayUpdate(a, first) == null)
    var calls = 0
    println(a.getAndUpdate(0, { old ->
        calls++
        if (calls == 1) a[0] = forced
        next
    }) === forced)
    println(calls)
    println(a[0] === next)
    calls = 0
    println(a.updateAndGet(0, {
        calls++
        if (calls == 1) a[0] = forced
        null
    }) == null)
    println(calls)
    println(a[0] == null)
    calls = 0
    println(a.getAndAccumulate(0, first, { old, x ->
        calls++
        if (calls == 1) a[0] = forced
        x
    }) === forced)
    println(calls)
    println(a[0] === first)
    calls = 0
    println(a.accumulateAndGet(0, next, { old, x ->
        calls++
        if (calls == 1) a[0] = forced
        x
    }) === next)
    println(calls)
    println(a[0] === next)
    println(a.getAndUpdate(0) { null } === next)
    println(a.updateAndGet(0) { first } === first)
    println(a.getAndAccumulate(0, null) { old, x -> x } === first)
    println(a.accumulateAndGet(0, next) { old, x -> x } === next)
    println(a[1] == null)
    val b = AtomicReferenceArray<Long>(1)
    println(b.getAndUpdate(0) { 4294967297L } == null)
    println(b.updateAndGet(0) { 4294967298L } == 4294967298L)
    println(b.getAndAccumulate(0, -4294967297L) { old, x -> x } == 4294967298L)
    println(b.accumulateAndGet(0, null) { old, x -> x } == null)
}
private fun caseMessageFormatQuotedLiteralAppend() {
    val locale = java.util.Locale("en", "US")
    for (pattern in listOf("it''s '{0}' {0} 'open", "'a''b' {0}", "''{0}''", "'%‰;{x}' {0}")) {
        println(java.text.MessageFormat(pattern, locale).format(arrayOf<Any?>("x")))
    }
    val format = java.text.MessageFormat("''{0,number,'%'0.0}''", locale)
    println(format.format(arrayOf<Any?>(12)))
    println(format.format(arrayOf<Any?>(-12)))
}

private fun caseJavaAtomicIntegerDirectConstruction() {
    val counter = AtomicInteger(0)
    counter.incrementAndGet()
    counter.incrementAndGet()
    counter.addAndGet(3)
    println(counter.get())
}

private fun caseLocalTimeMinusExtremes() {
    val time = java.time.LocalTime.of(23, 59, 59, 999_999_999)
    for (amount in longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE, -1L, 0L, 1L)) {
        println(time.minusHours(amount).toNanoOfDay())
        println(time.minusMinutes(amount).toNanoOfDay())
        println(time.minusSeconds(amount).toNanoOfDay())
        println(time.minusNanos(amount).toNanoOfDay())
    }
}

fun caseJavaCollectionSort(): String {
    val values = ArrayList<Int>()
    values.add(3)
    values.add(1)
    values.add(2)
    Collections.sort(values)
    return "${values.joinToString(",")}|${values.javaClass.simpleName}"
}

private class CopyList<E>(initial: Collection<E>) : ArrayList<E>(initial)
private class CopyLinkedSet<E>(initial: Collection<E>) : LinkedHashSet<E>(initial)
private class CopyTreeSet<E : Comparable<E>>(initial: Collection<E>) : java.util.TreeSet<E>(initial)
private class CopyHashMap<K, V>(initial: Map<K, V>) : HashMap<K, V>(initial)
private class CopyLinkedMap<K, V>(initial: Map<K, V>) : LinkedHashMap<K, V>(initial)

private fun printLocalDateShift(date: java.time.LocalDate, amount: Long, years: Boolean) {
    try {
        val shifted = if (years) date.plusYears(amount) else date.plusMonths(amount)
        println(shifted.toString())
    } catch (e: java.time.DateTimeException) {
        println(e.message)
    }
}

private fun caseLocalDateMonthYearBounds() {
    val date = java.time.LocalDate.of(2024, 2, 29)
    val currentMonth = 2024L * 12L + 1L
    val minMonth = -999_999_999L * 12L - currentMonth
    val maxMonth = 999_999_999L * 12L + 11L - currentMonth
    for (amount in longArrayOf(0L, 1L, -1L, 51_539_607_552L, Long.MIN_VALUE, Long.MAX_VALUE, minMonth - 1L, minMonth, maxMonth, maxMonth + 1L)) {
        printLocalDateShift(date, amount, false)
    }
    val minYear = -999_999_999L - 2024L
    val maxYear = 999_999_999L - 2024L
    for (amount in longArrayOf(0L, 1L, -1L, 4_294_967_296L, Long.MIN_VALUE, Long.MAX_VALUE, minYear - 1L, minYear, maxYear, maxYear + 1L)) {
        printLocalDateShift(date, amount, true)
    }
}

private fun caseCollectionCopyConstructorDelegation() {
    val list = CopyList(listOf("a", "b"))
    println(list.size)
    println(list[1])
    list.add("c")
    println(list.size)

    val set = CopyLinkedSet(listOf("x", "y"))
    println(set.size)
    println(set.contains("y"))

    val tree = CopyTreeSet(listOf("b", "a"))
    println(tree.size)
    println(tree.first())

    val map = CopyHashMap(mapOf("k" to 1, "j" to 2))
    println(map.size)
    println(map["j"])
    map["i"] = 3
    println(map.size)

    val linkedMap = CopyLinkedMap(mapOf("m" to 4))
    println(linkedMap.size)
    println(linkedMap["m"])
}

private fun caseMessageFormatQuotedNumberPatterns() {
    val locale = java.util.Locale("en", "US")
    for (style in listOf("0.00", "'0;'0.00", "'#'0;('0;'0)", "''0", "'%'0.0", "0.0;'neg;'0.0")) {
        val format = java.text.MessageFormat("{0,number," + style + "}", locale)
        println(format.format(arrayOf<Any?>(12)))
        println(format.format(arrayOf<Any?>(-12)))
    }
    try { java.text.MessageFormat("{0,number,0;0;0}", locale); println("accepted") }
    catch (e: IllegalArgumentException) { println("rejected") }
}

private fun caseJavaSystemOutputFormatting() {
    System.out.println(42)
    System.out.println(4.5)
    System.out.println(true)
    System.out.println('Z')
    System.out.println(charArrayOf('a', 'b'))
    System.out.println(null as Any?)
    System.out.print("x")
    System.out.print(7)
    System.out.println()
    System.out.printf("n=%d s=%s%n", 1, "two")
    System.out.printf("%5d|%-5d|%05d%n", 42, 42, 42)
    System.out.format("f=%d%n", 9)
    System.out.printf("%s", "chained").println()
}

open class JavaClassBase {
    fun inheritedVisible(): String = "base"
    private fun inheritedHidden(): String = "hidden"
}

class JavaClassDerived : JavaClassBase() {
    fun declaredVisible(): String = "derived"
    private fun declaredHidden(): String = "hidden"
}

class JavaClassUnrelated

private fun hasJavaClassMethod(methods: Array<java.lang.reflect.Method>, name: String): Boolean {
    for (method in methods) {
        if (method.getName() == name) return true
    }
    return false
}

private fun printIsoOffsetDateTime(year: Int, second: Int, nano: Int, offsetSeconds: Int) {
    val local = java.time.LocalDateTime.of(year, 1, 1, 0, 0, second, nano)
    val offset = java.time.ZoneOffset.ofTotalSeconds(offsetSeconds)
    val formatter = java.time.format.DateTimeFormatter.ISO_OFFSET_DATE_TIME
    println(formatter.format(java.time.OffsetDateTime.of(local, offset)))
    println(formatter.format(java.time.ZonedDateTime.of(local, offset)))
}

private fun caseIsoOffsetDateTime() {
    printIsoOffsetDateTime(2024, 0, 0, 0)
    printIsoOffsetDateTime(2024, 1, 0, -64_800)
    printIsoOffsetDateTime(2024, 0, 100_000_000, 3_661)
    printIsoOffsetDateTime(2024, 0, 1_000, -3_661)
    printIsoOffsetDateTime(2024, 59, 1, 64_800)
    printIsoOffsetDateTime(-1, 0, 120_000_000, 0)
    printIsoOffsetDateTime(10_000, 0, 123_456_789, 1)
}

private fun caseJavaClassAssignabilityAndInheritedMethods() {
    println(JavaClassBase::class.java.isAssignableFrom(JavaClassDerived::class.java))
    println(JavaClassDerived::class.java.isAssignableFrom(JavaClassBase::class.java))
    println(JavaClassDerived::class.java.isAssignableFrom(JavaClassDerived::class.java))
    println(JavaClassBase::class.java.isAssignableFrom(JavaClassUnrelated::class.java))
    println(Any::class.java.isAssignableFrom(JavaClassDerived::class.java))
    println(Int::class.java.name)
    println(Double::class.java.name)
    println(String::class.java.name)
    println(BooleanArray::class.java.name)
    println(ByteArray::class.java.name)
    println(CharArray::class.java.name)
    println(DoubleArray::class.java.name)
    println(FloatArray::class.java.name)
    println(IntArray::class.java.name)
    println(LongArray::class.java.name)
    println(ShortArray::class.java.name)
    println(IntArray::class.java.simpleName)
    val output: Any = System.out
    println(output === System.out)

    val methods = JavaClassDerived::class.java.getMethods()
    println(hasJavaClassMethod(methods, "declaredVisible"))
    println(hasJavaClassMethod(methods, "inheritedVisible"))
    println(!hasJavaClassMethod(methods, "declaredHidden"))
    println(!hasJavaClassMethod(methods, "inheritedHidden"))

    println("x".javaClass.isInstance("y"))
    println("x".javaClass.simpleName)
    println("x".javaClass.getSimpleName())
}

private class JavaClassAssignabilityShadow {
    fun isAssignableFrom(other: JavaClassAssignabilityShadow): Int = if (other === this) 7 else 9
}
private fun typedJavaClassAssignable(base: java.lang.Class<*>, derived: java.lang.Class<*>): kotlin.Boolean = base.isAssignableFrom(derived)
private fun nullableJavaClassAssignable(base: java.lang.Class<*>?, derived: java.lang.Class<*>): kotlin.Boolean? = base?.isAssignableFrom(derived)
private fun printPeriodCheckedArithmetic(p: java.time.Period, other: java.time.Period, scalar: Int, weeks: Int) {
    for (op in 0..5) {
        try {
            val value = when (op) {
                0 -> p.plus(other)
                1 -> p.minus(other)
                2 -> p.multipliedBy(scalar)
                3 -> java.time.Period.ofWeeks(weeks)
                4 -> p.normalized()
                else -> p.negated()
            }
            println(value.toString())
            println(value.isZero())
        } catch (e: ArithmeticException) {
            println(e.message)
        }
    }
}

private fun casePeriodCheckedArithmetic() {
    printPeriodCheckedArithmetic(java.time.Period.of(1, -13, 3), java.time.Period.of(-1, 13, -3), 2, -2)
    printPeriodCheckedArithmetic(java.time.Period.of(Int.MAX_VALUE, 12, Int.MIN_VALUE), java.time.Period.of(1, 1, 1), 2, Int.MAX_VALUE)
    printPeriodCheckedArithmetic(java.time.Period.of(Int.MIN_VALUE, -12, Int.MAX_VALUE), java.time.Period.of(-1, -1, -1), -1, Int.MIN_VALUE)
}

private fun caseJavaClassAssignabilityBooleanType() {
    val a: kotlin.Boolean = JavaClassBase::class.java.isAssignableFrom(JavaClassDerived::class.java)
    val b: kotlin.Boolean = JavaClassDerived::class.java.isAssignableFrom(JavaClassBase::class.java)
    println(a)
    println(b)
    println(typedJavaClassAssignable(JavaClassBase::class.java, JavaClassDerived::class.java))
    println(typedJavaClassAssignable(JavaClassBase::class.java, JavaClassUnrelated::class.java))
    println(!b && a)
    println(if (a) "yes" else "no")
    println(nullableJavaClassAssignable(null, JavaClassBase::class.java))
    println(nullableJavaClassAssignable(JavaClassBase::class.java, JavaClassDerived::class.java))
    val boxed: Any = a
    println(boxed)
    val shadow = JavaClassAssignabilityShadow()
    println(shadow.isAssignableFrom(shadow))
    println(shadow.isAssignableFrom(JavaClassAssignabilityShadow()))
}


private fun printOffsetDateTimeComparison(a: java.time.OffsetDateTime, b: java.time.OffsetDateTime) {
    println(a.isBefore(b))
    println(a.isAfter(b))
    println(a.isEqual(b))
    println(a == b)
}

private fun caseOffsetDateTimeInstantComparison() {
    val a = java.time.OffsetDateTime.of(2024, 2, 29, 23, 59, 59, 123_456_789, java.time.ZoneOffset.UTC)
    val b = a.withOffsetSameInstant(java.time.ZoneOffset.ofTotalSeconds(3_661))
    printOffsetDateTimeComparison(a, a)
    printOffsetDateTimeComparison(a, b)
    printOffsetDateTimeComparison(b, a)
    printOffsetDateTimeComparison(a, a.plusNanos(1L))
    printOffsetDateTimeComparison(a, b.plusNanos(-1L))
    printOffsetDateTimeComparison(java.time.OffsetDateTime.MIN, java.time.OffsetDateTime.MAX)
}

private fun caseKUU2296JavaNoSuchElementException() {
    val noArgument = NoSuchElementException()
    check(noArgument.message == null)

    val created = JavaNoSuchElementException("empty")
    val kotlinType: kotlin.NoSuchElementException = created
    check(kotlinType === created)
    check(kotlinType.message == "empty")
    check(kotlinType.toString() == "java.util.NoSuchElementException: empty")

    try {
        throw created
    } catch (caught: NoSuchElementException) {
        check(caught === created)
        println(caught.message)
    }
}

private fun ClassMappingProbemapped(type: java.lang.Class<String>): KClass<String> = type.kotlin
private fun ClassMappingProbeprimitive(type: KClass<Int>): java.lang.Class<Int>? = type.javaPrimitiveType
private fun <T : Any> ClassMappingProbegeneric(type: java.lang.Class<T>): KClass<T> = type.kotlin

private class ClassMappingProbeMappingSample

private fun printInstantEpochMillis(seconds: Long, nanos: Long) {
    try {
        println(java.time.Instant.ofEpochSecond(seconds, nanos).toEpochMilli())
    } catch (_: ArithmeticException) {
        println("instant epoch milliseconds overflow")
    }
}

private fun caseInstantEpochMillisBoundaries() {
    printInstantEpochMillis(-1L, 999_999_999L)
    printInstantEpochMillis(-1L, 1L)
    printInstantEpochMillis(0L, 999_999L)
    printInstantEpochMillis(Long.MIN_VALUE / 1_000L - 1L, 191_999_999L)
    printInstantEpochMillis(Long.MIN_VALUE / 1_000L - 1L, 192_000_000L)
    printInstantEpochMillis(Long.MIN_VALUE / 1_000L - 1L, 192_000_001L)
    printInstantEpochMillis(Long.MAX_VALUE / 1_000L, 807_999_999L)
    printInstantEpochMillis(Long.MAX_VALUE / 1_000L, 808_000_000L)
    printInstantEpochMillis(Long.MAX_VALUE / 1_000L + 1L, 0L)
}

private fun caseJvmClassMappingIssue2062() {
    println(ClassMappingProbemapped("value".javaClass) == String::class)
    val integer = ClassMappingProbeprimitive(Int::class)
    println(integer != null)
    println(integer!!.kotlin == Int::class)
    println(integer === ClassMappingProbeprimitive(Int::class))
    println(ClassMappingProbegeneric(integer) == Int::class)
    val erased: Any = integer
    println(erased is java.lang.Class<*>)
    println((erased as java.lang.Class<Int>).kotlin == Int::class)
    println(Boolean::class.javaPrimitiveType!!.kotlin == Boolean::class)
    println(Byte::class.javaPrimitiveType!!.kotlin == Byte::class)
    println(Short::class.javaPrimitiveType!!.kotlin == Short::class)
    println(Long::class.javaPrimitiveType!!.kotlin == Long::class)
    println(Char::class.javaPrimitiveType!!.kotlin == Char::class)
    println(Float::class.javaPrimitiveType!!.kotlin == Float::class)
    println(Double::class.javaPrimitiveType!!.kotlin == Double::class)
    println(String::class.javaPrimitiveType == null)
    println(Unit::class.javaPrimitiveType == null)
    println(UInt::class.javaPrimitiveType == null)
    println(ClassMappingProbeMappingSample::class.javaPrimitiveType == null)
    println(ClassMappingProbeMappingSample().javaClass.kotlin == ClassMappingProbeMappingSample::class)
    println(Nothing::class.javaPrimitiveType != null)
    println(Nothing::class.javaPrimitiveType!!.kotlin == Nothing::class)
    try {
        String::class.javaPrimitiveType!!
        println("unexpected")
    } catch (e: NullPointerException) {
        println("null rejected")
    }
}

private class ClassMappingProbeJavaClassIdentityBox(val value: Int)

private fun caseJavaDurationUnitFactoryOverflow() {
    for (unit in longArrayOf(86_400L, 3_600L, 60L)) {
        for (count in longArrayOf(
            Long.MIN_VALUE, Long.MIN_VALUE / unit - 1L, Long.MIN_VALUE / unit,
            -1L, 0L, 1L, Long.MAX_VALUE / unit, Long.MAX_VALUE / unit + 1L, Long.MAX_VALUE
        )) {
            try {
                val value = when (unit) {
                    86_400L -> java.time.Duration.ofDays(count)
                    3_600L -> java.time.Duration.ofHours(count)
                    else -> java.time.Duration.ofMinutes(count)
                }
                println(value.getSeconds())
                println(value.getNano())
                println(value.isZero())
            } catch (_: ArithmeticException) {
                println("unit factory overflow")
            }
        }
    }
}

private fun caseJavaClassHandlesAreInternedForSameRuntimeType() {
    println(ClassMappingProbeJavaClassIdentityBox(5).javaClass == ClassMappingProbeJavaClassIdentityBox(6).javaClass)
    println(ClassMappingProbeJavaClassIdentityBox(5).javaClass === ClassMappingProbeJavaClassIdentityBox(6).javaClass)
    println(5.javaClass == 6.javaClass)
    println(5.javaClass === 6.javaClass)
    println("x".javaClass == "y".javaClass)
    println("x".javaClass === "y".javaClass)
}

private fun ClassMappingProbebox(): String {
    val voidClass = Void::class
    val primitiveClass = voidClass.javaPrimitiveType
    val nothingClass = Nothing::class
    val nothingPrimitiveClass = nothingClass.javaPrimitiveType
    return if (primitiveClass?.kotlin == voidClass && nothingPrimitiveClass?.kotlin == nothingClass) {
        "OK"
    } else {
        "FAIL"
    }
}

private fun caseLocalDateEpochDayBounds() {
    for (epochDay in longArrayOf(
        Long.MIN_VALUE, -1_568_704_592_609L, -365_243_219_163L,
        -365_243_219_162L, -365_243_219_161L, -1L, 0L, 1L,
        365_241_780_470L, 365_241_780_471L, 365_241_780_472L,
        1_568_704_592_610L, Long.MAX_VALUE
    )) {
        try {
            val date = java.time.LocalDate.ofEpochDay(epochDay)
            println(date.toEpochDay())
            println(date.toString())
        } catch (e: java.time.DateTimeException) {
            println(e.message)
        }
    }
}

private fun caseJvmClassMappingIssue2391() {
    println(ClassMappingProbebox())
}

private fun digestContractHexSha1(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

private fun caseJavaDurationCheckedConversions() {
    val values = listOf(
        java.time.Duration.ofNanos(-1L), java.time.Duration.ofNanos(-1_000_001L),
        java.time.Duration.ofNanos(1_000_001L), java.time.Duration.ofNanos(Long.MIN_VALUE),
        java.time.Duration.ofNanos(Long.MAX_VALUE),
        java.time.Duration.ofMillis(Long.MIN_VALUE), java.time.Duration.ofMillis(Long.MAX_VALUE),
        java.time.Duration.ofSeconds(-9_223_372_036_854_776L, 191_000_000L),
        java.time.Duration.ofSeconds(9_223_372_036_854_775L, 808_000_000L),
        java.time.Duration.ofSeconds(Long.MIN_VALUE), java.time.Duration.ofSeconds(Long.MAX_VALUE)
    )
    for (value in values) {
        try { println(value.toMillis()) } catch (e: ArithmeticException) { println("millis overflow") }
        try { println(value.toNanos()) } catch (e: ArithmeticException) { println("nanos overflow") }
    }
}

private fun caseDigestSha1() {
    val md = MessageDigest.getInstance("SHA-1")
    println(md.algorithm)
    println(md.digestLength)
    println(digestContractHexSha1(md.digest("abc".encodeToByteArray())))
    println(digestContractHexSha1(MessageDigest.getInstance("SHA-1").digest()))

    val incremental = MessageDigest.getInstance("SHA-1")
    incremental.update("a".encodeToByteArray())
    incremental.update('b'.code.toByte())
    incremental.update("c".encodeToByteArray())
    println(digestContractHexSha1(incremental.digest()))
    println(digestContractHexSha1(incremental.digest()))

    // JDK digest(data) appends to buffered input rather than resetting.
    incremental.update("zzz".encodeToByteArray())
    println(digestContractHexSha1(incremental.digest("abc".encodeToByteArray())))

    val multiBlock = ByteArray(200) { (it % 256).toByte() }
    println(digestContractHexSha1(MessageDigest.getInstance("SHA-1").digest(multiBlock)))

    // Inputs straddling the 56-byte padding boundary and the
    // 64-byte block edge.
    for (size in listOf(55, 56, 64, 65)) {
        val boundary = ByteArray(size) { (it * 7 + 3).toByte() }
        for (name in listOf("MD5", "SHA-1", "SHA-224", "SHA-256")) {
            println(digestContractHexSha1(MessageDigest.getInstance(name).digest(boundary)))
        }
    }

    val output = ByteArray(30)
    val written = MessageDigest.getInstance("SHA-1").digest(output, 4, 20)
    println(written)
    println(digestContractHexSha1(output))

    println(MessageDigest.getInstance("sha-1").digestLength)
    println(digestContractHexSha1(MessageDigest.getInstance("SHA1").digest("abc".encodeToByteArray())))
    println(digestContractHexSha1(MessageDigest.getInstance("SHA").digest("abc".encodeToByteArray())))

    val sliced = MessageDigest.getInstance("SHA-1")
    val wrapped = "xxabcxx".encodeToByteArray()
    sliced.update(wrapped, 2, 3)
    println(digestContractHexSha1(sliced.digest()))

    println(digestContractHexSha1(MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())))
    println(MessageDigest.getInstance("MD5").digestLength)
    println(digestContractHexSha1(MessageDigest.getInstance("SHA-256").digest("abc".encodeToByteArray())))

    try {
        MessageDigest.getInstance("FOO")
    } catch (e: NoSuchAlgorithmException) {
        println(e.message)
    }
}

private fun digestContractHexSha256(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

private fun caseMessageFormatNumberDigitRendering() {
    for (locale in listOf(java.util.Locale("en", "US"), java.util.Locale("de", "DE"))) {
        for (style in listOf("#,##0.00", "0000.00", "¤0.00")) {
            val format = java.text.MessageFormat("{0,number," + style + "}", locale)
            println(format.format(arrayOf<Any?>(1234.5)))
            println(format.format(arrayOf<Any?>(-12.5)))
        }
        val scientific = java.text.MessageFormat("{0,number,0.00E0}", locale)
        println(scientific.format(arrayOf<Any?>(1234.5)))
        println(scientific.format(arrayOf<Any?>(0.125)))
    }
}

private fun caseDigestSha256() {
    val md = MessageDigest.getInstance("SHA-256")
    println(md.algorithm)
    println(md.digestLength)
    println(digestContractHexSha256(md.digest("abc".encodeToByteArray())))
    println(digestContractHexSha256(MessageDigest.getInstance("SHA-256").digest()))

    val incremental = MessageDigest.getInstance("SHA-256")
    incremental.update("a".encodeToByteArray())
    incremental.update('b'.code.toByte())
    incremental.update("c".encodeToByteArray())
    println(digestContractHexSha256(incremental.digest()))
    println(digestContractHexSha256(incremental.digest()))

    // JDK digest(data) appends to buffered input rather than resetting.
    incremental.update("zzz".encodeToByteArray())
    println(digestContractHexSha256(incremental.digest("abc".encodeToByteArray())))

    val multiBlock = ByteArray(200) { (it % 256).toByte() }
    println(digestContractHexSha256(MessageDigest.getInstance("SHA-256").digest(multiBlock)))

    val output = ByteArray(40)
    val written = MessageDigest.getInstance("SHA-256").digest(output, 4, 32)
    println(written)
    println(digestContractHexSha256(output))

    println(MessageDigest.getInstance("sha-256").digestLength)
    println(digestContractHexSha256(MessageDigest.getInstance("SHA256").digest("abc".encodeToByteArray())))

    println(digestContractHexSha256(MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())))
    println(MessageDigest.getInstance("MD5").digestLength)

    try {
        MessageDigest.getInstance("FOO")
    } catch (e: NoSuchAlgorithmException) {
        println(e.message)
    }
}

private fun printDurationNormalization(seconds: Long, adjustment: Long) {
    try {
        val value = java.time.Duration.ofSeconds(seconds, adjustment)
        println(value.getSeconds())
        println(value.getNano())
        println(value.isZero())
    } catch (e: ArithmeticException) { println("normalization overflow") }
}

private fun printDurationNanoShift(value: java.time.Duration, amount: Long, subtract: Boolean) {
    try {
        val shifted = if (subtract) value.minusNanos(amount) else value.plusNanos(amount)
        println(shifted.getSeconds())
        println(shifted.getNano())
        println(shifted.isZero())
    } catch (e: ArithmeticException) {
        println(e.message)
    }
}

private fun caseJavaDurationNormalizationOverflow() {
    printDurationNormalization(1L, -1_000_000_000L)
    printDurationNormalization(0L, -1L)
    printDurationNormalization(0L, Long.MIN_VALUE)
    printDurationNormalization(0L, Long.MAX_VALUE)
    printDurationNormalization(Long.MAX_VALUE, 999_999_999L)
    printDurationNormalization(Long.MAX_VALUE, 1_000_000_000L)
    printDurationNormalization(Long.MAX_VALUE - 1L, 1_999_999_999L)
    printDurationNormalization(Long.MIN_VALUE, 0L)
    printDurationNormalization(Long.MIN_VALUE, -1L)
    printDurationNormalization(Long.MIN_VALUE + 1L, -1_000_000_000L)
    printDurationNormalization(Long.MIN_VALUE + 1L, -1_000_000_001L)

    println("[DurationNanoShifts]")
    val value = java.time.Duration.ofSeconds(0L, 1L)
    for (amount in longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE, -1L, 0L, 1L)) {
        printDurationNanoShift(value, amount, false)
        printDurationNanoShift(value, amount, true)
    }
    val minDuration = java.time.Duration.ofSeconds(Long.MIN_VALUE, 0L)
    val maxDuration = java.time.Duration.ofSeconds(Long.MAX_VALUE, 999_999_999L)
    printDurationNanoShift(minDuration, -1L, false)
    printDurationNanoShift(minDuration, 1L, true)
    printDurationNanoShift(maxDuration, 1L, false)
    printDurationNanoShift(maxDuration, -1L, true)
    printDurationNanoShift(maxDuration, 1_000_000_000L, false)
    printDurationNanoShift(minDuration, 1_000_000_000L, true)
}

private fun digestContractHexMessageDigestSha2(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

private fun caseDigestMessageDigestSha2() {
    // JDK canonical vectors for "abc" and the empty message across
    // the SHA-2 family, MD2, and the SHA-3 family.
    val algorithms = listOf(
        "SHA-224", "SHA-384", "SHA-512", "SHA-512/224", "SHA-512/256",
        "MD2", "SHA3-224", "SHA3-256", "SHA3-384", "SHA3-512"
    )
    for (name in algorithms) {
        val md = MessageDigest.getInstance(name)
        println(name + "|" + md.digestLength + "|" + digestContractHexMessageDigestSha2(md.digest("abc".encodeToByteArray())) + "|" + digestContractHexMessageDigestSha2(md.digest()))
    }

    // Incremental update and the JDK digest(data) append contract.
    val incremental = MessageDigest.getInstance("SHA-512")
    incremental.update("ab".encodeToByteArray())
    incremental.update(byteArrayOf('c'.code.toByte()))
    incremental.update("d".encodeToByteArray())
    println(digestContractHexMessageDigestSha2(incremental.digest()))

    val appended = MessageDigest.getInstance("SHA3-256")
    appended.update("zzz".encodeToByteArray())
    println(digestContractHexMessageDigestSha2(appended.digest("abc".encodeToByteArray())))

    // JDK-accepted alias spellings.
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA512").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA512/224").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA512/256").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("sha3-256").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("md2").digest("abc".encodeToByteArray())))

    // Inputs straddling the SHA-512 128-byte block edge and the
    // SHA-3 rate boundaries.
    for (size in listOf(111, 112, 113, 127, 128, 129)) {
        val boundary = ByteArray(size) { (it * 7 + 3).toByte() }
        for (name in listOf("SHA-512", "SHA-512/224", "SHA-512/256")) {
            println(name + "|" + size + "|" + digestContractHexMessageDigestSha2(MessageDigest.getInstance(name).digest(boundary)))
        }
        println("SHA3-256|" + size + "|" + digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA3-256").digest(boundary)))
    }

    // Multi-block input.
    val multiBlock = ByteArray(200) { (it % 256).toByte() }
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("MD2").digest(multiBlock)))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA-384").digest(multiBlock)))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA3-512").digest(multiBlock)))

    // digest(output, offset, length) writes digestLength bytes.
    val output = ByteArray(80)
    val written = MessageDigest.getInstance("SHA-512").digest(output, 8, 64)
    println(written)
    println(digestContractHexMessageDigestSha2(output))

    // Existing algorithms keep working.
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())))
    println(MessageDigest.getInstance("MD5").digestLength)
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA-1").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA-256").digest("abc".encodeToByteArray())))

    for (name in listOf("SHA3", "FOO", "SHA_512", "SHA-512-256", "SHA512256", "SHAKE-128", "SHAKE128256")) {
        try {
            MessageDigest.getInstance(name)
            println(name + "|NO-THROW")
        } catch (e: NoSuchAlgorithmException) {
            println(name + "|" + e.message)
        }
    }
}

private fun caseZonedDateTimeIsoInstant() {
    for (offset in intArrayOf(-64_800, -19_800, -3_661, 0, 3_661, 19_800, 64_800)) {
        for (nano in intArrayOf(0, 1, 1_000, 1_000_000, 123_456_789)) {
            val value = java.time.ZonedDateTime.of(
                2024, 2, 29, 23, 59, 59, nano, java.time.ZoneOffset.ofTotalSeconds(offset)
            )
            println(java.time.format.DateTimeFormatter.ISO_INSTANT.format(value))
        }
    }
    val midnight = java.time.ZonedDateTime.of(
        2024, 3, 1, 0, 0, 0, 0, java.time.ZoneOffset.ofTotalSeconds(64_800)
    )
    println(java.time.format.DateTimeFormatter.ISO_INSTANT.format(midnight))
}

private fun caseMessageDigestIsEqualComparisonContract() {
    val digest = java.security.MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())
    val copy = digest.copyOf()
    val differentFirst = digest.copyOf()
    differentFirst[0] = (differentFirst[0] + 1).toByte()
    val differentLast = digest.copyOf()
    differentLast[15] = (differentLast[15] + 1).toByte()
    val shorter = digest.copyOfRange(0, 15)
    val longer = digest + byteArrayOf(0)

    println(java.security.MessageDigest.isEqual(digest, copy))
    println(java.security.MessageDigest.isEqual(digest, digest))
    println(java.security.MessageDigest.isEqual(digest, differentFirst))
    println(java.security.MessageDigest.isEqual(digest, differentLast))
    println(java.security.MessageDigest.isEqual(digest, shorter))
    println(java.security.MessageDigest.isEqual(digest, longer))
    println(java.security.MessageDigest.isEqual(null, null))
    println(java.security.MessageDigest.isEqual(digest, null))
    println(java.security.MessageDigest.isEqual(null, digest))
    println(java.security.MessageDigest.isEqual(ByteArray(0), ByteArray(0)))
}

private fun caseLineNumberReaderRepeatedReset() {
    val reader = java.io.LineNumberReader(java.io.StringReader("prefix\nA\u0000B\uD800C\nsuffix"))
    println(reader.readLine())
    reader.mark(32)
    val data = CharArray(6)
    for (round in 0..2) {
        if (round > 0) reader.reset()
        println(reader.read(data, 0, data.size))
        println(data[0].code)
        println(data[1].code)
        println(data[2].code)
        println(data[3].code)
        println(data[4].code)
        println(data[5].code)
        println(reader.getLineNumber())
    }
    println(reader.readLine())
    reader.close()
    try { reader.reset(); println("reset accepted") }
    catch (e: java.io.IOException) { println("closed reset") }

    for (size in intArrayOf(Int.MIN_VALUE, -1, 0, 1, 2)) {
        val source = java.io.StringReader("abc")
        try {
            val sized = java.io.LineNumberReader(source, size)
            println("$size accepted ${sized.read()}")
            sized.close()
        } catch (e: IllegalArgumentException) {
            println("$size ${e.message} ${source.read()}")
            source.close()
        }
    }

    val counter = java.io.LineNumberReader(java.io.StringReader("abc"))
    println(counter.getLineNumber())
    counter.setLineNumber(Int.MIN_VALUE)
    println("${counter.getLineNumber()} ${counter.read()}")
    counter.setLineNumber(-1)
    println(counter.getLineNumber())
    counter.close()
    println(counter.getLineNumber())
    for (value in intArrayOf(Int.MIN_VALUE, 0, Int.MAX_VALUE)) {
        counter.setLineNumber(value)
        println(counter.getLineNumber())
    }
    try { counter.read(); println("read accepted") }
    catch (_: java.io.IOException) { println("closed read") }
}

class TrackingReader : Reader() {
    private var next = 0
    var closed = false
        private set

    override fun read(buffer: CharArray, offset: Int, length: Int): Int {
        check(!closed)
        if (length == 0) return 0
        val text = "one\r\ntwo\n"
        if (next >= text.length) return -1
        val count = minOf(length, text.length - next)
        for (i in 0 until count) buffer[offset + i] = text[next + i]
        next += count
        return count
    }

    override fun close() { closed = true }
}

private class ReaderTextChunkProbe(private val fails: Boolean) : Reader() {
    val sizes = mutableListOf<Int>()
    var closed = false
    val failure = java.io.IOException("reader text failure")
    private var first = true

    override fun read(buffer: CharArray, offset: Int, length: Int): Int {
        sizes.add(length)
        if (!first) {
            if (fails) throw failure
            return -1
        }
        first = false
        buffer[offset] = 'A'
        buffer[offset + 1] = '\uD800'
        buffer[offset + 2] = '\u0000'
        return 3
    }

    override fun close() { closed = true }
}

private fun caseReaderReadTextChunks() {
    val normal = ReaderTextChunkProbe(false)
    val text = normal.readText()
    println(text.map { it.code })
    println(normal.sizes)
    println(normal.closed)
    println(normal.readText().length)
    println(normal.sizes)
    val failing = ReaderTextChunkProbe(true)
    try {
        failing.readText()
        println("accepted")
    } catch (e: java.io.IOException) {
        println(e === failing.failure)
    }
    println(failing.sizes)
    println(failing.closed)
}

private class CopyRangeReader(private val fail: Boolean) : java.io.Reader() {
    val failure = java.io.IOException("reader")
    var reads = ""
    var calls = 0
    var closed = false
    var seen: CharArray? = null

    override fun read(buffer: CharArray, offset: Int, length: Int): Int {
        reads += "/" + length
        if (seen != null && seen !== buffer) reads += "changed"
        seen = buffer
        calls += 1
        if (calls == 3 && fail) throw failure
        if (calls > 2) return -1
        buffer[offset] = if (calls == 1) 'A' else 0xD800.toChar()
        buffer[offset + 1] = if (calls == 1) 0.toChar() else 'B'
        return 2
    }

    override fun close() { closed = true }
}

private class CopyRangeWriter(private val source: CopyRangeReader, private val fail: Boolean) : java.io.Writer() {
    val failure = java.io.IOException("writer")
    var writes = ""
    var lifecycle = ""

    override fun write(text: String) { writes += "text" }

    override fun write(buffer: CharArray, offset: Int, length: Int) {
        writes += "/" + offset + ":" + length
        if (source.seen !== buffer) writes += "changed"
        if (fail) throw failure
        var index = 0
        while (index < length) {
            writes += "," + buffer[offset + index].code
            index++
        }
    }

    override fun flush() { lifecycle += "flush" }
    override fun close() { lifecycle += "close" }
}

private fun checkReaderCopyRanges(failRead: Boolean, failWrite: Boolean) {
    val source = CopyRangeReader(failRead)
    val sink = CopyRangeWriter(source, failWrite)
    val reader: java.io.Reader = source
    val writer: java.io.Writer = sink
    try {
        val count: Long = if (failRead || failWrite) reader.copyTo(writer, 2) else reader.copyTo(writer)
        println(count)
    } catch (error: java.io.IOException) {
        println(error === source.failure)
        println(error === sink.failure)
    }
    println(source.reads)
    println(sink.writes)
    println(source.closed)
    println("life=" + sink.lifecycle)
}

private fun caseReaderCopyRanges() {
    checkReaderCopyRanges(false, false)
    checkReaderCopyRanges(true, false)
    checkReaderCopyRanges(false, true)
    val reader: java.io.Reader = java.io.StringReader("A\u0000\uD83D\uDE03Z")
    val writer = java.io.StringWriter()
    println(reader.copyTo(writer, 1))
    println(reader.copyTo(writer, 1))
    val text = writer.toString()
    println(text.length)
    println(text[1].code)
    println(text[2].code)
    println(text[3].code)
}

private open class RangeWriterProbe : java.io.Writer() {
    var trace = ""
    val failure = java.io.IOException("range")

    open fun marker(): Int = 123

    override fun write(text: String) {
        trace += "T" + text
    }

    override fun write(buffer: CharArray, offset: Int, length: Int) {
        if (offset < 0) throw failure
        trace += "R" + offset + "/" + length
        if (length > 0) trace += ":" + buffer[offset].code
    }

    override fun flush() { trace += "F" }
    override fun close() { trace += "C" }
}

private fun writeRangeThroughBase(writer: java.io.Writer, chars: CharArray) {
    writer.write(chars, 1, 2)
    writer.write(chars, chars.size, 0)
}

private fun checkRangeFailure(writer: java.io.Writer, data: CharArray) {
    try {
        writer.write(data, data.size, 1)
        println("accepted")
    } catch (_: IndexOutOfBoundsException) {
        println("bounds")
    }
}

private fun caseCustomWriterRange() {
    val data = charArrayOf('x', 'A', 'B', 'y')
    val custom = RangeWriterProbe()
    val base: java.io.Writer = custom
    custom.write(data, 2, 1)
    writeRangeThroughBase(base, data)
    base.write("Z")
    base.flush()
    try {
        base.write(data, -1, 1)
        println("accepted")
    } catch (error: java.io.IOException) {
        println(error === custom.failure)
    }
    base.close()
    println(custom.trace)
    println(custom.marker())
}

private fun caseBoxedStringWriterRange() {
    val data = charArrayOf('x', 0xD800.toChar(), 0.toChar(), 'y')
    val string = java.io.StringWriter()
    string.write(data, 3, 1)
    writeRangeThroughBase(string, data)
    checkRangeFailure(string, data)
    val result = string.toString()
    println(result.length)
    println(result[0].code)
    println(result[1].code)
    println(result[2].code)
}

private class RangeWriterRelay(target: java.io.Writer) : java.io.FilterWriter(target) {
    override fun write(buffer: CharArray, offset: Int, length: Int) {
        super.write(buffer, offset, length)
    }
}

private fun caseForwardedWriterRange() {
    val data = charArrayOf('x', 'A', 'B', 'y')
    val sink = java.io.StringWriter()
    val buffered = java.io.BufferedWriter(sink, 16)
    buffered.write(data, 2, 1)
    writeRangeThroughBase(buffered, data)
    checkRangeFailure(buffered, data)
    val base: java.io.Writer = buffered
    base.flush()
    println(sink.toString())
    base.close()
    try {
        base.write(data, 0, 1)
        println("accepted")
    } catch (_: java.io.IOException) {
        println("closed")
    }
    val array = java.io.CharArrayWriter()
    array.write(data, 2, 1)
    writeRangeThroughBase(array, data)
    checkRangeFailure(array, data)
    println(array.toString())
    val custom = RangeWriterProbe()
    val relay = RangeWriterRelay(custom)
    writeRangeThroughBase(relay, data)
    println(custom.trace)
    val printing = java.io.PrintWriter(custom)
    writeRangeThroughBase(printing, data)
    println(custom.trace)
    println(printing.checkError())
    val asWriter: java.io.Writer = printing
    asWriter.write(data, -1, 1)
    println(printing.checkError())
}

private fun caseStringWriterRange() {
    val writer = java.io.StringWriter()
    val chars = charArrayOf('x', 0xD800.toChar(), 'a', 0xDC00.toChar(),
        0xD83D.toChar(), 0xDE00.toChar(), 0.toChar(), 0xE000.toChar(), 'y')
    writer.write(chars, 1, 7)
    writer.write(chars, chars.size, 0)
    for (offset in listOf(-1, 1, Int.MAX_VALUE)) {
        try {
            writer.write(chars, offset, if (offset == 1) Int.MAX_VALUE else 1)
            println("accepted")
        } catch (e: IndexOutOfBoundsException) {
            println("IndexOutOfBoundsException")
        }
    }
    writer.close()
    writer.write(chars, 2, 1)
    val text = writer.toString()
    println(text.length)
    for (unit in text) println(unit.code)
}

private fun caseFilePathComponentHelpers() {
    val target = java.io.File("/alpha//beta/")
    println(target.absolutePath)
    println(target.toRelativeString(java.io.File("/alpha/gamma")))
    println(target.toRelativeString(java.io.File("/alpha")))
    println("same:${target.toRelativeString(java.io.File("/alpha/beta"))}")
    println(java.io.File("/alpha//beta/../gamma/.").normalize().path)
    println(java.io.File("/").normalize().path)
    println(java.io.File("alpha/beta/../gamma").normalize().path)
    try { target.toRelativeString(java.io.File("alpha")); println("roots accepted") }
    catch (_: IllegalArgumentException) { println("roots rejected") }
}

private fun caseReaderUseLinesContracts() {
    val markerReader = java.io.StringReader("abc")
    markerReader.mark(0)
    markerReader.read()
    try {
        markerReader.mark(-1)
        println("accepted")
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    markerReader.reset()
    println(markerReader.read())
    markerReader.mark(Int.MAX_VALUE)
    println(markerReader.read())
    markerReader.reset()
    println(markerReader.read())
    markerReader.close()
    try {
        markerReader.mark(Int.MIN_VALUE)
        println("accepted")
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    try {
        markerReader.mark(0)
        println("accepted")
    } catch (e: java.io.IOException) {
        println(e.javaClass.simpleName)
    }
    val success = TrackingReader()
    val closedChars = java.io.CharArrayReader(charArrayOf('a'))
    closedChars.close()
    for (operation in 0..6) {
        try {
            when (operation) {
                0 -> closedChars.read()
                1 -> closedChars.read(CharArray(1), 0, 1)
                2 -> closedChars.read(CharArray(1), -1, 1)
                3 -> closedChars.skip(-1L)
                4 -> closedChars.ready()
                5 -> closedChars.mark(0)
                else -> closedChars.reset()
            }
            println("accepted")
        } catch (e: java.io.IOException) {
            println("$operation:${e.javaClass.simpleName}:${e.message}")
        }
    }
    val raw: Reader = success
    val lines = raw.useLines { values: Sequence<String> -> values.toList().joinToString("|") }
    println("$lines/${success.closed}")
    val readiness = java.io.StringReader("x")
    println(readiness.ready())
    readiness.read()
    println(readiness.ready())
    println(java.io.StringReader("").ready())
    readiness.close()
    try {
        println(readiness.ready())
    } catch (e: java.io.IOException) {
        println(e.javaClass.simpleName)
    }
    val failure = TrackingReader()
    val buffered = BufferedReader(failure)
    try {
        buffered.useLines<Unit> { values ->
            println(values.first())
            throw IllegalArgumentException("callback")
        }
    } catch (problem: IllegalArgumentException) { println("${problem.message}/${failure.closed}") }
    val closedReader = java.io.StringReader("x")
    closedReader.close()
    for (operation in 0..6) {
        try {
            when (operation) {
                0 -> closedReader.read()
                1 -> closedReader.read(CharArray(1), 0, 1)
                2 -> closedReader.read(CharArray(1), -1, 1)
                3 -> closedReader.skip(Long.MIN_VALUE)
                4 -> closedReader.ready()
                5 -> closedReader.mark(0)
                else -> closedReader.reset()
            }
            println("accepted")
        } catch (e: java.io.IOException) {
            println("$operation:${e.javaClass.simpleName}:${e.message}")
        }
    }
    val once = TrackingReader()
    println(once.useLines { values ->
        val first = values.first()
        val second = try { values.first(); "reused" } catch (_: IllegalStateException) { "once" }
        "$first/$second"
    })
    val charRewind = java.io.CharArrayReader("abcdef".toCharArray(), 1, 4)
    println("${charRewind.skip(-1L)}:${charRewind.read()}")
    charRewind.mark(0)
    println("${charRewind.skip(Long.MIN_VALUE)}:${charRewind.read()}")
    charRewind.reset()
    println(charRewind.read())
    println("${charRewind.skip(Long.MAX_VALUE)}:${charRewind.skip(-1L)}:${charRewind.read()}")
    val emptyChars = java.io.CharArrayReader(CharArray(0))
    println("${emptyChars.skip(Long.MIN_VALUE)}:${emptyChars.read()}")
    charRewind.close()
    try {
        println(charRewind.skip(-1L))
    } catch (e: java.io.IOException) {
        println(e.javaClass.simpleName)
    }
    val absent: Reader? = null
    println(absent?.useLines { println("unexpected") })
    val rightOverlap = "abcde".toCharArray()
    val rightReader = java.io.CharArrayReader(rightOverlap)
    println("${rightReader.read(rightOverlap, 1, 3)}:${rightOverlap.concatToString()}:${rightReader.read()}")
    val leftOverlap = "abcde".toCharArray()
    val leftReader = java.io.CharArrayReader(leftOverlap)
    leftReader.skip(1L)
    println("${leftReader.read(leftOverlap, 0, 3)}:${leftOverlap.concatToString()}:${leftReader.read()}")
    val distinctSource = "abcde".toCharArray()
    val distinctDestination = "XXXXX".toCharArray()
    val distinctReader = java.io.CharArrayReader(distinctSource, 1, 3)
    println("${distinctReader.read(distinctDestination, 2, 3)}:${distinctSource.concatToString()}:${distinctDestination.concatToString()}")
    println("${distinctReader.read(distinctDestination, 0, 0)}:${distinctReader.read()}")
    val overlapUnits = charArrayOf('\uD800', '\u0000', '\uDC00', 'Z')
    val unitsReader = java.io.CharArrayReader(overlapUnits)
    println("${unitsReader.read(overlapUnits, 1, 3)}:${overlapUnits[0].code},${overlapUnits[1].code},${overlapUnits[2].code},${overlapUnits[3].code}")
    try {
        println(unitsReader.read(overlapUnits, -1, 1))
    } catch (e: IndexOutOfBoundsException) {
        println(e.javaClass.simpleName)
    }
    println(unitsReader.read())
    println(once.closed)
    val rewind = java.io.StringReader("abcd")
    println("${rewind.skip(-1L)}:${rewind.read()}")
    println(rewind.skip(1L))
    rewind.mark(0)
    println("${rewind.skip(Long.MIN_VALUE)}:${rewind.read()}")
    rewind.reset()
    println("${rewind.skip(-1L)}:${rewind.read()}")
    println("${rewind.skip(Long.MAX_VALUE)}:${rewind.skip(-1L)}:${rewind.read()}")
    val empty = java.io.StringReader("")
    println("${empty.skip(Long.MIN_VALUE)}:${empty.skip(0L)}:${empty.read()}")
    val units = java.io.StringReader("A\uD83D\uDE00B")
    println("${units.skip(3L)}:${units.skip(-1L)}:${units.read()}")
    rewind.close()
    try {
        println(rewind.skip(Long.MIN_VALUE))
    } catch (e: java.io.IOException) {
        println(e.javaClass.simpleName)
    }
}

private fun caseCharBufferLiveSubsequence() {
    val backing = charArrayOf('a', 'b', 'c', 'd')
    val parent = CharBuffer.wrap(backing).position(1).mark().limit(3)
    val sub = parent.subSequence(0, 1) as CharBuffer
    println("${sub.toString()}:${sub.position()}:${sub.limit()}:${sub.capacity()}:${sub.isReadOnly}")
    backing[1] = 'z'
    println(sub.toString())
    try { sub.reset(); println("unexpected mark") }
    catch (_: java.nio.InvalidMarkException) { println("sub-mark-unset") }
    sub.position(2)
    println(parent.reset().position())
    println(parent.limit())
    val empty = parent.subSequence(2, 2) as CharBuffer
    println("${empty.toString()}:${empty.position()}:${empty.limit()}:${empty.capacity()}")

    val sliced = parent.slice().position(1)
    val slicedSub = sliced.subSequence(0, 1) as CharBuffer
    println("${slicedSub.toString()}:${slicedSub.position()}:${slicedSub.limit()}:${slicedSub.capacity()}")
    slicedSub.put(1, 'y')
    println(backing[2])
    println(parent.toString())

    val readOnly = parent.asReadOnlyBuffer()
    val readOnlySub = readOnly.subSequence(1, 2) as CharBuffer
    println("${readOnlySub.toString()}:${readOnlySub.isReadOnly}:${readOnlySub.position()}:${readOnlySub.limit()}")
    backing[2] = 'w'
    println(readOnlySub.toString())
    try { readOnlySub.put(2, 'q'); println("unexpected write") }
    catch (_: java.nio.ReadOnlyBufferException) { println("sub-readonly") }
    for ((from, to) in listOf(-1 to 0, 1 to 0, 0 to 3)) {
        try { parent.subSequence(from, to); println("unexpected bounds") }
        catch (_: IndexOutOfBoundsException) { println("sub-bounds") }
    }
}

private fun printJavaTimeResult(compute: () -> Any) {
    try {
        println(compute().toString())
    } catch (e: java.time.DateTimeException) {
        println("date-time: " + e.message)
    } catch (e: ArithmeticException) {
        println("arithmetic: " + e.message)
    }
}

private fun attemptPipe(label: String, block: () -> Unit) {
    try {
        block()
        println("$label => OK")
    } catch (e: Exception) {
        println("$label => ${e.javaClass.simpleName}: ${e.message}")
    }
}

private fun casePipedReaderWriter() {
    val r1 = java.io.PipedReader()
    attemptPipe("read-unconnected") { r1.read() }
    val w1 = java.io.PipedWriter()
    attemptPipe("write-unconnected") { w1.write(65) }
    attemptPipe("write-str-unconnected") { w1.write("hi") }

    val small = CharArray(2)
    attemptPipe("unconnected-range-read") { r1.read(small, 1, 2) }
    attemptPipe("unconnected-range-write") { w1.write(small, 1, 2) }
    attemptPipe("unconnected-range-string") { w1.write("hi", 1, 2) }
    r1.close()
    w1.close()

    val r2 = java.io.PipedReader()
    val w2 = java.io.PipedWriter()
    r2.connect(w2)
    attemptPipe("connect-twice") { r2.connect(java.io.PipedWriter()) }
    attemptPipe("writer-connect-twice") { w2.connect(java.io.PipedReader()) }
    attemptPipe("read-bounds") { r2.read(small, 1, 2) }
    attemptPipe("write-bounds") { w2.write(small, 1, 2) }
    attemptPipe("string-bounds") { w2.write("hi", 1, 2) }
    w2.write("hello")
    println("ready-with-data=" + r2.ready())
    println("read1=" + r2.read())
    val buf = CharArray(4)
    val n = r2.read(buf, 0, 4)
    println("readN=$n rest=${String(buf, 0, n)}")
    println("ready=" + r2.ready())
    w2.close()
    println("after-close-read=" + r2.read())
    attemptPipe("write-after-wclose") { w2.write(66) }
    r2.close()
    attemptPipe("write-after-rclose") { w2.write(67) }
    println("markSupported=" + r2.markSupported())

    val r3 = java.io.PipedReader()
    val w3 = java.io.PipedWriter(r3)
    w3.write(CharArray(10) { 'a' + it })
    println("skip=" + r3.skip(3))
    val all = CharArray(7)
    val got = r3.read(all, 0, 7)
    println("got=$got text=${String(all, 0, got)}")
    w3.close()
    r3.close()

    val w4 = java.io.PipedWriter()
    val r4 = java.io.PipedReader(w4)
    w4.write(65)
    w4.close()
    println("drain=${r4.read()} eof=${r4.read()}")
    r4.close()
    casePipedTransfer()
}

private fun casePipedTransfer() {
    val source = java.io.PipedReader()
    val sink = java.io.PipedWriter()
    sink.connect(source)
    val payload = CharArray(3000) { 'a' + (it % 26) }
    payload[1023] = '\uD83D'
    payload[1024] = '\uDE03'
    payload[2047] = '\u0000'
    payload[2048] = '\uFFFF'
    val data = CharArray(payload.size)
    val failures = arrayOfNulls<Throwable>(2)
    var total = 0
    val consumer = java.lang.Thread {
        try {
            while (total < data.size) {
                val count = source.read(data, total, data.size - total)
                if (count < 0) break
                check(count > 0)
                total += count
            }
            check(source.read() == -1)
        } catch (failure: Throwable) {
            failures[0] = failure
        } finally {
            source.close()
        }
    }
    val producer = java.lang.Thread {
        try {
            sink.write(payload)
        } catch (failure: Throwable) {
            failures[1] = failure
        } finally {
            sink.close()
        }
    }
    consumer.isDaemon = true
    producer.isDaemon = true
    try {
        consumer.start()
        producer.start()
        consumer.join(5000L)
        producer.join(5000L)
        check(!consumer.isAlive && !producer.isAlive) { "Piped transfer timed out" }
        failures[0]?.let { throw it }
        failures[1]?.let { throw it }
        check(total == data.size && data.contentEquals(payload))
        println("reader-got=$total first=${data[0]} last=${data[2999]}")
        println("pipe-done")
    } finally {
        try { sink.close() } finally { source.close() }
    }
}

private fun caseJavaTimeCheckedArithmetic() {
    val min = Long.MIN_VALUE
    val max = Long.MAX_VALUE
    val one = java.time.Duration.ofSeconds(1L)
    printJavaTimeResult { java.time.Duration.ofSeconds(max).plus(one) }
    printJavaTimeResult { java.time.Duration.ofSeconds(min).minus(one) }
    printJavaTimeResult { java.time.Duration.ZERO.minus(java.time.Duration.ofSeconds(min)) }
    printJavaTimeResult { java.time.Duration.ofSeconds(-1L).minus(java.time.Duration.ofSeconds(min)) }
    printJavaTimeResult { java.time.Duration.ofSeconds(5L, 7L).minus(java.time.Duration.ofSeconds(6L, 9L)) }
    printJavaTimeResult { one.minusMillis(min) }
    printJavaTimeResult { java.time.Instant.ofEpochSecond(1L).plusSeconds(max) }
    printJavaTimeResult { java.time.Instant.ofEpochSecond(-1L).plusSeconds(min) }
    printJavaTimeResult { java.time.Instant.ofEpochSecond(1L).minusSeconds(min) }
    printJavaTimeResult { java.time.Instant.ofEpochSecond(1L).plus(java.time.Duration.ofSeconds(max)) }
    printJavaTimeResult { java.time.Instant.ofEpochSecond(1L).minus(java.time.Duration.ofSeconds(min)) }
    printJavaTimeResult { java.time.Instant.ofEpochSecond(5L, 7L).minus(java.time.Duration.ofSeconds(6L, 9L)) }
    printJavaTimeResult { java.time.Instant.EPOCH.minusMillis(min) }

    val date = java.time.LocalDate.of(2024, 1, 31)
    printJavaTimeResult { date.plusWeeks(max) }
    printJavaTimeResult { date.minusWeeks(min) }
    printJavaTimeResult { date.minusWeeks(2L) }
    printJavaTimeResult { date.minusDays(min) }
    printJavaTimeResult { date.minusYears(min) }
    val september = java.time.LocalDate.of(2024, 9, 1)
    printJavaTimeResult { september.minusMonths(min) }
    printJavaTimeResult { java.time.LocalDateTime.of(september, java.time.LocalTime.MIN).minusMonths(min) }

    val dateTime = java.time.LocalDateTime.of(2024, 1, 1, 0, 0)
    val offsetDateTime = java.time.OffsetDateTime.of(dateTime, java.time.ZoneOffset.UTC)
    printJavaTimeResult { dateTime.minusYears(min) }
    printJavaTimeResult { dateTime.minusWeeks(min) }
    printJavaTimeResult { dateTime.minusDays(min) }
    printJavaTimeResult { dateTime.minusHours(min) }
    printJavaTimeResult { dateTime.minusMinutes(min) }
    printJavaTimeResult { dateTime.minusSeconds(min) }
    printJavaTimeResult { dateTime.minus(java.time.Duration.ofSeconds(min)) }
    printJavaTimeResult { offsetDateTime.minusYears(min) }
    printJavaTimeResult { offsetDateTime.minusWeeks(min) }
    printJavaTimeResult { offsetDateTime.minusDays(min) }
    printJavaTimeResult { offsetDateTime.minusHours(min) }
    printJavaTimeResult { offsetDateTime.minusMinutes(min) }
    printJavaTimeResult { offsetDateTime.minusSeconds(min) }
    for (amount in longArrayOf(-25L, -1L, 0L, 1L, 24L, 25L, 1_441L, 86_401L)) {
        printJavaTimeResult { dateTime.minusHours(amount) }
        printJavaTimeResult { dateTime.minusMinutes(amount) }
        printJavaTimeResult { dateTime.minusSeconds(amount) }
        printJavaTimeResult { offsetDateTime.minusHours(amount) }
    }
}

fun main() {
    println("[buffered_writer_idempotent_factory]")
    caseBufferedWriterIdempotentFactory()
    println("[char_buffer_live_subsequence]")
    caseCharBufferLiveSubsequence()
    println("[checked_sorted_navigation]")
    caseCheckedSortedNavigation()
    println("[piped_reader_writer]")
    casePipedReaderWriter()
    println("[PeriodBetweenReverseMonth]")
    casePeriodBetweenReverseMonth()
    println("[jvm_class_mapping]")
    caseJvmClassMappingIssue2062()
    println("[LocalDateMonthYearBounds]")
    caseLocalDateMonthYearBounds()
    println("[java_class_identity]")
    caseJavaClassHandlesAreInternedForSameRuntimeType()
    println("[scanner_line_token_eof]")
    caseScannerLineAndTokenEof()
    println("[input_stream_copy_to_defaults]")
    caseInputStreamCopyToDefaults()
    println("[java_void_primitive_type]")
    caseJvmClassMappingIssue2391()
    println("[JavaDurationUnitFactoryOverflow]")
    caseJavaDurationUnitFactoryOverflow()
    println("[sha1_message_digest_contract]")
    caseDigestSha1()
    println("[java_duration_checked_conversions]")
    caseJavaDurationCheckedConversions()
    println("[sha256_message_digest_contract]")
    caseDigestSha256()
    println("[message_format_number_digit_rendering]")
    caseMessageFormatNumberDigitRendering()
    println("[sha2_family_message_digest_contract]")
    caseDigestMessageDigestSha2()
    println("[java_duration_normalization_overflow]")
    caseJavaDurationNormalizationOverflow()

    println("[DateTimeMinusNanosExtremes]")
    caseDateTimeMinusNanosExtremes()
    println("[kuu_2296_java_no_such_element_exception]")
    caseKUU2296JavaNoSuchElementException()
    println("[uuid_parse_diagnostics]")
    caseUuidParseDiagnostics()
    println("[migrated_java_uuid_to_kotlin_uuid_preserves_both_halves_and_nil]")
    caseMigratedJavaUuidToKotlinUuidPreservesBothHalvesAndNil()
    println("[IsoOffsetDateTime]")
    caseIsoOffsetDateTime()
    println("[migrated_uuid_at_reads_nil_uuid_from_byte_buffer]")
    caseMigratedUuidAtReadsNilUuidFromByteBuffer()
    println("[LocalTimeMinusExtremes]")
    caseLocalTimeMinusExtremes()
    println("[migrated_uuid_put_uuid_round_trip_preserves_value]")
    caseMigratedUuidPutUuidRoundTripPreservesValue()
    println("[uuid_byte_array_size_diagnostics]")
    caseUuidByteArraySizeDiagnostics()
    println("[migrated_uuid_put_uuid_overwrites_buffer]")
    caseMigratedUuidPutUuidOverwritesBuffer()
    println("[LocalDateEpochDayBounds]")
    caseLocalDateEpochDayBounds()
    println("[JavaAtomicIntegerDirectConstruction]")
    caseJavaAtomicIntegerDirectConstruction()
    println("[OffsetDateTimeInstantComparison]")
    caseOffsetDateTimeInstantComparison()
    caseJavaAtomicReferenceArrayCheckedBounds()
    println("[PeriodCheckedArithmetic]")
    casePeriodCheckedArithmetic()
    caseJavaAtomicReferenceArrayUpdates()
    println("[line_number_reader_repeated_reset]")
    caseLineNumberReaderRepeatedReset()
    println("[java_collection_sort] ${caseJavaCollectionSort()}")
    println("[LocalDateTimeDayCarry]")
    caseLocalDateTimeDayCarry()
    println("[java_system_output_formatting]")
    caseJavaSystemOutputFormatting()
    println("[java_url_relative_path_query_boundaries]")
    caseURLRelativePathAndQueryBoundaries()
    println("[java_class_assignability_and_inherited_methods]")
    caseJavaClassAssignabilityAndInheritedMethods()
    println("[message_format_quoted_literal_append]")
    caseMessageFormatQuotedLiteralAppend()
    println("[java_class_assignability_boolean_type]")
    caseJavaClassAssignabilityBooleanType()
    println("[message_format_quoted_number_patterns]")
    caseMessageFormatQuotedNumberPatterns()
    println("[collection_copy_constructor_delegation]")
    caseCollectionCopyConstructorDelegation()
    println("[java_uri_raw_component_path_boundaries]")
    caseURIRawComponentAndPathBoundaries()
    println("[modifier_words]")
    caseModifierWords()
    println("[artifact_java_illegal_argument_alias]")
    caseArtifactJavaIllegalArgumentAlias()
    println("[ZonedDateTimeIsoInstant]")
    caseZonedDateTimeIsoInstant()
    println("[message_digest_is_equal]")
    caseMessageDigestIsEqualComparisonContract()
    println("[string_writer_range]")
    caseStringWriterRange()
    println("[custom_writer_range]")
    caseCustomWriterRange()
    println("[boxed_string_writer_range]")
    caseBoxedStringWriterRange()
    println("[forwarded_writer_range]")
    caseForwardedWriterRange()
    println("[file_path_component_helpers]")
    caseFilePathComponentHelpers()
    println("[reader_read_text_chunks]")
    caseReaderReadTextChunks()
    caseReaderCopyRanges()
    println("[reader_use_lines_contracts]")
    caseReaderUseLinesContracts()
    println("[InstantEpochMillisBoundaries]")
    caseInstantEpochMillisBoundaries()
    println("[JavaTimeCheckedArithmetic]")
    caseJavaTimeCheckedArithmetic()
}



private fun caseURLRelativePathAndQueryBoundaries() {
    val base = java.net.URL("http://user@h:81/a/b?old")
    for (spec in listOf("", "#f", "/x?new", "/x?", "c", "../c?d#e", "c?x?y", "//other/x", "https://z/x")) {
        println(java.net.URL(base, spec).toExternalForm())
    }
    val directory = java.net.URL("http://h/a/?old")
    for (spec in listOf("?q", "?", "?#f")) {
        println(java.net.URL(directory, spec).toExternalForm())
    }
}

private fun caseModifierWords() {
    val masks = intArrayOf(0, 0x09E0, 0x2000, 0xFFFF, 0x10001, Int.MIN_VALUE or 0x48, 0x400, 0x200)
    for (mask in masks) {
        val words = java.lang.reflect.Modifier.toString(mask)
        println("$mask:$words")
    }
}

private fun caseArtifactJavaIllegalArgumentAlias() {
    val cause = Throwable("cause")
    val noArgument = IllegalArgumentException()
    check(noArgument.message == null)

    val messageOnly = IllegalArgumentException("message")
    check(messageOnly.message == "message")

    val causeOnly = JavaIllegalArgumentException(cause)
    check(causeOnly.cause === cause)
    check(causeOnly.message == cause.toString())

    val messageAndCause = JavaIllegalArgumentException("message and cause", cause)
    val kotlinType: kotlin.IllegalArgumentException = messageAndCause
    val importedType: IllegalArgumentException = kotlinType
    val aliasedType: JavaIllegalArgumentException = importedType
    check(aliasedType.message == "message and cause")
    check(aliasedType.cause === cause)
    check(aliasedType is kotlin.IllegalArgumentException)
    check(aliasedType.toString() == "java.lang.IllegalArgumentException: message and cause")

    try { require(false) { "bad argument" } }
    catch (e: IllegalArgumentException) { println(e.message) }
}

private fun caseURIRawComponentAndPathBoundaries() {
    for (text in listOf("http://h/a/b?x=1#f", "mailto:x@y", "/p?q#f", "a/b", "#only", "//h")) {
        val uri = java.net.URI(text)
        println("${uri.rawPath}|${uri.rawQuery}|${uri.rawSchemeSpecificPart}|${uri.rawFragment}")
    }
    val base = java.net.URI("http://h/a/b?x=1")
    println(base.resolve("c?d#e"))
    println(base.resolve("#f"))
    println(java.net.URI("http://h/a/").relativize(java.net.URI("http://h/a/c?d")))
    println(java.net.URI("http", "h", "/p", "q", "f"))
    println(java.net.URI(null, null, "a", "", null))
    println(java.net.URI("http", "h", "", null, null))
}

private class FailBoundComparator : Comparator<Int> {
    var fail = false
    override fun compare(a: Int, b: Int): Int {
        if (fail) throw IllegalStateException("bound comparator")
        return a.compareTo(b)
    }
}
private fun printLocalDateTimeCarry(value: java.time.LocalDateTime, amount: Long) {
    for (unit in 0..3) {
        try {
            val shifted = when (unit) {
                0 -> value.plusHours(amount)
                1 -> value.plusMinutes(amount)
                2 -> value.plusSeconds(amount)
                else -> value.plusNanos(amount)
            }
            println(shifted.toString())
        } catch (_: java.time.DateTimeException) {
            println("date-time range rejection")
        }
    }
}

private fun caseLocalDateTimeDayCarry() {
    printLocalDateTimeCarry(java.time.LocalDateTime.of(-999_999_999, 1, 1, 12, 0, 0, 0), -1L)
    printLocalDateTimeCarry(java.time.LocalDateTime.of(-999_999_999, 1, 1, 0, 0, 0, 0), -1L)
    printLocalDateTimeCarry(java.time.LocalDateTime.of(999_999_999, 12, 31, 23, 59, 59, 999_999_999), 1L)
    printLocalDateTimeCarry(java.time.LocalDateTime.of(2024, 2, 29, 23, 59, 59, 999_999_999), 1L)
}

private fun caseCheckedSortedNavigation() {
    val cmp = FailBoundComparator()
    val set = java.util.TreeSet<Int>(cmp)
    set.add(1); set.add(3); set.add(5)
    val map = java.util.TreeMap<Int,Int>(cmp)
    map[1]=10; map[3]=30; map[5]=50
    println(listOf(set.lower(3),set.floor(3),set.ceiling(3),set.higher(3)))
    println(listOf(map.lowerKey(3),map.floorKey(3),map.ceilingKey(3),map.higherKey(3)))
    val sv=(set.subSet(1,5) as java.util.NavigableSet<Int>).descendingSet()
    val mv=(map.subMap(1,5) as java.util.NavigableMap<Int,Int>).descendingMap()
    println(listOf(sv.lower(3),sv.floor(3),sv.ceiling(3),sv.higher(3)))
    println(listOf(mv.lowerKey(3),mv.floorKey(3),mv.ceilingKey(3),mv.higherKey(3)))
    cmp.fail=true
    for (op in listOf<()->Any?>({set.lower(3)},{map.floorKey(3)},{sv.ceiling(3)},{mv.higherKey(3)})){
        try { println(op()) } catch(e: IllegalStateException){println(e.message)}
    }
}

private fun printDateTimeMinusNanos(value: java.time.LocalDateTime, amount: Long) {
    try {
        println(value.minusNanos(amount).toString())
    } catch (_: java.time.DateTimeException) {
        println("date-time range rejection")
    }
    val offset = java.time.ZoneOffset.ofTotalSeconds(3_661)
    try {
        println(java.time.OffsetDateTime.of(value, offset).minusNanos(amount).toString())
    } catch (_: java.time.DateTimeException) {
        println("offset date-time range rejection")
    }
}

private fun caseDateTimeMinusNanosExtremes() {
    val date = java.time.LocalDateTime.of(2024, 2, 29, 0, 0, 0, 1)
    for (amount in longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE, -1L, 0L, 1L)) {
        printDateTimeMinusNanos(date, amount)
    }
    val minimum = java.time.LocalDateTime.of(-999_999_999, 1, 1, 0, 0, 0, 0)
    val maximum = java.time.LocalDateTime.of(999_999_999, 12, 31, 23, 59, 59, 999_999_999)
    printDateTimeMinusNanos(minimum, Long.MIN_VALUE)
    printDateTimeMinusNanos(minimum, Long.MAX_VALUE)
    printDateTimeMinusNanos(maximum, Long.MIN_VALUE)
}
