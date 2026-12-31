// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve JVM stdlib declaration resolution without compiler classpath.
// DIFF_JVM_RUNTIME_PARITY: m22-blank-class-dual-runtime

import kotlin.properties.PropertyDelegateProvider
import kotlin.properties.ReadOnlyProperty
import kotlin.reflect.KProperty
import kotlin.time.Duration
import kotlin.time.DurationUnit
import kotlin.time.toDuration

fun absoluteSeconds(value: Duration?): Long? = value?.absoluteValue?.inWholeSeconds
fun absoluteOrZero(value: Duration?): Duration = value?.absoluteValue ?: Duration.ZERO

private fun formattedSeconds(value: Duration?): String? = value?.toString(DurationUnit.SECONDS, 2)

private fun caseDurationUnitFormatting() {
    val d = 1250.toDuration(DurationUnit.MILLISECONDS)
    println(d.toString(DurationUnit.SECONDS))
    println(d.toString(unit = DurationUnit.MILLISECONDS))
    println(d.toString(decimals = 1, unit = DurationUnit.MINUTES))
    println(formattedSeconds(d))
    println(formattedSeconds(null))
    println((-d).toString(DurationUnit.SECONDS, 1))
    println(30.toDuration(DurationUnit.MICROSECONDS).toString(DurationUnit.MINUTES, 6))
    println(18.toDuration(DurationUnit.NANOSECONDS).toString(DurationUnit.HOURS, 11))
    println(500_000_000_000_000_256L.toDuration(DurationUnit.NANOSECONDS).toString(DurationUnit.MICROSECONDS, 1))
    println(2675.toDuration(DurationUnit.MILLISECONDS).toString(DurationUnit.SECONDS, 2))
    println(d.toString(DurationUnit.SECONDS, 20))
    println(Long.MAX_VALUE.toDuration(DurationUnit.NANOSECONDS).toString(DurationUnit.NANOSECONDS, 6))
    println(1_047_414_707.toDuration(DurationUnit.DAYS).toString(DurationUnit.MICROSECONDS, 3))
    println(Duration.INFINITE.toString(DurationUnit.SECONDS, 2))
    try {
        println(d.toString(DurationUnit.SECONDS, -1))
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

private fun caseDurationAbsoluteValueSafeCallCompilesWithoutClasspath() {
    val negative: Duration? = (-30).toDuration(DurationUnit.SECONDS)
    println(absoluteSeconds(negative))
    println(absoluteSeconds(null))
    println(absoluteOrZero(negative).inWholeSeconds)
    println(absoluteOrZero(null).inWholeSeconds)
    val positive: Duration = 17.toDuration(DurationUnit.SECONDS)
    val absent: Duration? = null
    print("duration:")
    println(positive)
    println(negative)
    println(absent)
    println(17L)
    println()
}


private class CompoundBackingStorageProbe {
    var value: Int = 12
        set(amount) {
            field += amount
            field -= 1
            field *= 2
            field /= 3
            field %= 7
        }
}

private fun caseMappedLocalAndBackingStorage() {
    val nonnull: Duration = 17.toDuration(DurationUnit.SECONDS)
    val nullable: Duration? = nonnull
    val absent: Duration? = null
    println(nonnull.inWholeSeconds)
    println(nullable?.inWholeSeconds)
    println(absent?.inWholeSeconds)
    val unit: Unit = Unit
    println(unit)
    var number = 12
    number += 3
    number -= 1
    number *= 2
    number /= 3
    number %= 5
    println(number)
    var text = "prefix"
    text += number
    println(text)
    val backing = CompoundBackingStorageProbe()
    backing.value = 4
    println(backing.value)
}

private fun caseKuu4670DurationParseFunctionReferenceCompilesWithoutClasspath() {
    println(Duration.parseIsoStringOrNull("PT1H"))
    val parse = Duration.Companion::parseOrNull
    println(parse("1s"))
}


interface Holder

class ReadOnly(private val value: String) : ReadOnlyProperty<Holder, String> {
    override fun getValue(thisRef: Holder, property: KProperty<*>): String = value
}

class Provider : PropertyDelegateProvider<Holder, ReadOnlyProperty<Holder, String>> {
    override fun provideDelegate(thisRef: Holder, property: KProperty<*>): ReadOnlyProperty<Holder, String> = ReadOnly("typed")
}

fun provider(): PropertyDelegateProvider<Holder, ReadOnlyProperty<Holder, String>> = Provider()

class Command : Holder {
    val sam: String by PropertyDelegateProvider<Holder, ReadOnlyProperty<Holder, String>> { _, _ -> ReadOnly("sam") }
    val typed: String by provider()
}

private fun casePropertyDelegateProviderSamAndTypedDelegatesCompileWithoutClasspath() {
    val command = Command()
    println(command.sam)
    println(command.typed)
}

// Char iterator and OpenEndRange declarations use the same blank compilation/class runtime pairing.
fun caseCharIteratorNext() {
    val next = ('a'..'c').iterator().next()
    val nextChar = ('a'..'c' step 2).iterator().nextChar()
    check(next == 'a')
    check(nextChar == 'a')
    println(next)
    println(nextChar)
}

fun caseOpenEndRangeMembers() {
    val range: OpenEndRange<Char> = 'b'..'d'
    val start = range.start
    val endExclusive = range.endExclusive
    val containsStart = 'b' in range
    val containsOutside = 'e' in range
    val isEmpty = range.isEmpty()
    val empty: OpenEndRange<Char> = 'd'..'b'
    val reversedIsEmpty = empty.isEmpty()
    check(start == 'b')
    check(endExclusive == 'e')
    check(containsStart)
    check(!containsOutside)
    check(!isEmpty)
    check(reversedIsEmpty)
    println(start)
    println(endExclusive)
    println(containsStart)
    println(containsOutside)
    println(isEmpty)
    println(reversedIsEmpty)
}

private fun caseCharSequenceIterator() {
    val b = StringBuilder("a😀")
    val s: CharSequence = b
    val i: CharIterator = s.iterator()
    println(i.hasNext()); println(i.nextChar().code); println(i.next().code); println(i.nextChar().code)
    println(i.hasNext())
    try { i.nextChar() } catch(e: IndexOutOfBoundsException) { println("exhausted") }
    b.append('x'); b.append('y'); println(i.hasNext()); println(i.nextChar().code); println(i.hasNext())
    val j: CharIterator = "".iterator(); println(j.hasNext())
    try { j.nextChar() } catch(e: IndexOutOfBoundsException) { println("empty") }
    val k = "ab".iterator(); println(k.nextChar()); println(k.next()); println(k.hasNext())
    val loop: CharSequence = StringBuilder("A😀")
    for (ch in loop) println(ch.code)
    val one = loop.iterator()
    val two = loop.iterator()
    println(one.nextChar().code); println(one.nextChar().code); println(two.nextChar().code)
}

fun main() {
    println("[duration_unit_formatting]")
    caseDurationUnitFormatting()
    println("[duration_absolute_value_safe_call_compiles_without_classpath]")
    caseDurationAbsoluteValueSafeCallCompilesWithoutClasspath()
    println("[kuu4670_duration_parse_function_reference_compiles_without_classpath]")
    caseKuu4670DurationParseFunctionReferenceCompilesWithoutClasspath()
    println("[mapped_local_and_backing_storage]")
    caseMappedLocalAndBackingStorage()
    println("[property_delegate_provider_sam_and_typed_delegates_compile_without_classpath]")
    casePropertyDelegateProviderSamAndTypedDelegatesCompileWithoutClasspath()
    println("[char_iterator_next]")
    caseCharIteratorNext()
    println("[char_sequence_iterator]")
    caseCharSequenceIterator()
    println("[open_end_range_members]")
    caseOpenEndRangeMembers()
}
