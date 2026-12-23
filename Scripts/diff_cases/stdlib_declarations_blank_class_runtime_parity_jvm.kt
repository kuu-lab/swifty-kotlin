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

private fun caseDurationAbsoluteValueSafeCallCompilesWithoutClasspath() {
    val negative: Duration? = (-30).toDuration(DurationUnit.SECONDS)
    println(absoluteSeconds(negative))
    println(absoluteSeconds(null))
    println(absoluteOrZero(negative).inWholeSeconds)
    println(absoluteOrZero(null).inWholeSeconds)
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

private fun caseCharIteratorNextLinksAgainstOfficialAndRepositoryStdlibs() {
    println(('a'..'c').iterator().next())
    println(('a'..'c' step 2).iterator().nextChar())
}

private fun caseOpenEndRangeMembersLinkWithRuntimeOnlyStdlib() {
    val range: OpenEndRange<Char> = 'b'..'d'
    println(range.start)
    println(range.endExclusive)
    println('b' in range)
    println('e' in range)
    println(range.isEmpty())
    val empty: OpenEndRange<Char> = 'd'..'b'
    println(empty.isEmpty())
}

fun main() {
    println("[charIteratorNextLinksAgainstOfficialAndRepositoryStdlibs]")
    caseCharIteratorNextLinksAgainstOfficialAndRepositoryStdlibs()
    println("[openEndRangeMembersLinkWithRuntimeOnlyStdlib]")
    caseOpenEndRangeMembersLinkWithRuntimeOnlyStdlib()
    println("[duration_absolute_value_safe_call_compiles_without_classpath]")
    caseDurationAbsoluteValueSafeCallCompilesWithoutClasspath()
    println("[kuu4670_duration_parse_function_reference_compiles_without_classpath]")
    caseKuu4670DurationParseFunctionReferenceCompilesWithoutClasspath()
    println("[property_delegate_provider_sam_and_typed_delegates_compile_without_classpath]")
    casePropertyDelegateProviderSamAndTypedDelegatesCompileWithoutClasspath()
}
