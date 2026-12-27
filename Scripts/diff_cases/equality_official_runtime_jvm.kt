// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

import kotlin.coroutines.*
import kotlin.contracts.contract

private val officialEqualityResults = mutableListOf<String>()

private fun <T> observeEqualityOfficial(actual: T) {
    val text = actual.toString()
    officialEqualityResults.add(text)
    println(text)
}

fun <T> compareT(t: T, d: Double): Boolean = t === d
fun freshBox(): Any = 200
fun freshBox5(): Any = 5
private fun caseIdentityEqualityBoxesPrimitiveAgainstReferenceOperand() {
    // Reference vs primitive: valueOf box + if_acmp.
    val x: Any = -0.0
    observeEqualityOfficial(x === -0.0)
    val any5: Any = 5
    observeEqualityOfficial(any5 === 5)
    val any200: Any = 200
    observeEqualityOfficial(any200 === 200)
    val anyT: Any = true
    observeEqualityOfficial(anyT === true)
    val anyC: Any = 'z'
    observeEqualityOfficial(anyC === 'z')
    val anyL: Any = 5L
    observeEqualityOfficial(anyL === 5L)
    val anyF: Any = 1.5f
    observeEqualityOfficial(anyF === 1.5f)
    val b5: Byte = 5
    val anyB: Any = b5
    observeEqualityOfficial(anyB === b5)
    val s5: Short = 5
    val anyS: Any = s5
    observeEqualityOfficial(anyS === s5)
    // Nullable primitive vs primitive.
    val n5: Int? = 5
    observeEqualityOfficial(n5 === 5)
    observeEqualityOfficial(5 === n5)
    val n200: Int? = 200
    observeEqualityOfficial(n200 === 200)
    val i: Int = 5
    observeEqualityOfficial(n5 === i)
    observeEqualityOfficial(i === n5)
    observeEqualityOfficial(freshBox() === freshBox())
    observeEqualityOfficial(freshBox5() === freshBox5())
    // Primitive vs null.
    observeEqualityOfficial(i === null)
    observeEqualityOfficial(i !== null)
    val nNull: Int? = null
    observeEqualityOfficial(nNull === i)
    val aNull: Any? = null
    observeEqualityOfficial(aNull === 5)
    // A type parameter facing a primitive keeps reference identity.
    observeEqualityOfficial(compareT(7.0, 7.0))
    observeEqualityOfficial(compareT("x", 7.0))
}

private fun caseIdentityEqualityBetweenNonNullPrimitivesKeepsValueCompare() {
    val a: Int = 1000
    val b: Int = 1000
    observeEqualityOfficial(a === b)
    observeEqualityOfficial(a !== b)
    val d1: Double = 1.5
    val d2: Double = 1.5
    observeEqualityOfficial(d1 === d2)
    val nan: Double = Double.NaN
    observeEqualityOfficial(nan === nan)
    val l1: Long = 5L
    val l2: Long = 5L
    observeEqualityOfficial(l1 === l2)
    val t1: Boolean = true
    val t2: Boolean = true
    observeEqualityOfficial(t1 === t2)
    val c1: Char = 'x'
    val c2: Char = 'x'
    observeEqualityOfficial(c1 === c2)
    val by1: Byte = 7
    val by2: Byte = 7
    observeEqualityOfficial(by1 === by2)
    val i: Int = 5
    observeEqualityOfficial(i === i)
    val neg: Double = -0.0
    observeEqualityOfficial(neg === neg)
}

fun doubleEq(a: Double?, b: Double?) = a == b
fun doubleNe(a: Double?, b: Double?) = a != b
fun floatEq(a: Float?, b: Float?) = a == b
fun floatNe(a: Float?, b: Float?) = a != b
fun anyDoubleEq(a: Any?, b: Double?) = a == b
fun anyFloatEq(a: Any?, b: Float?) = a == b

private fun caseNullableFloatingEqualityPreservesIEEEAndObjectFallbacks() {
    observeEqualityOfficial(doubleEq(Double.NaN, Double.NaN))
    observeEqualityOfficial(doubleNe(Double.NaN, Double.NaN))
    observeEqualityOfficial(doubleEq(0.0, -0.0))
    observeEqualityOfficial(doubleNe(0.0, -0.0))
    observeEqualityOfficial(doubleEq(null, null))
    observeEqualityOfficial(doubleEq(null, 0.0))
    observeEqualityOfficial(doubleEq(0.0, null))
    observeEqualityOfficial(doubleNe(null, 0.0))

    observeEqualityOfficial(floatEq(Float.NaN, Float.NaN))
    observeEqualityOfficial(floatNe(Float.NaN, Float.NaN))
    observeEqualityOfficial(floatEq(0.0f, -0.0f))
    observeEqualityOfficial(floatNe(0.0f, -0.0f))
    observeEqualityOfficial(floatEq(null, null))
    observeEqualityOfficial(floatEq(null, 0.0f))
    observeEqualityOfficial(floatEq(0.0f, null))
    observeEqualityOfficial(floatNe(null, 0.0f))

    observeEqualityOfficial(anyDoubleEq(Double.NaN, Double.NaN))
    observeEqualityOfficial(anyDoubleEq(0.0, -0.0))
    observeEqualityOfficial(anyFloatEq(Float.NaN, Float.NaN))
    observeEqualityOfficial(anyFloatEq(0.0f, -0.0f))
}

private fun caseScalarMemberEqualsBoxesReceiverAndArgument() {
    observeEqualityOfficial('a'.equals('b'))
    observeEqualityOfficial('a'.equals('a'))
    val c: Char = 'x'
    observeEqualityOfficial(c.equals('x'))
    observeEqualityOfficial(c.equals('y'))
    observeEqualityOfficial(c.equals("x"))
    observeEqualityOfficial(c.equals(null))
    observeEqualityOfficial(c.equals(120))
    observeEqualityOfficial('a'.equals(97))
    observeEqualityOfficial(1.equals(1))
    observeEqualityOfficial(1.equals(1L))
    observeEqualityOfficial(1L.equals(1L))
    observeEqualityOfficial(true.equals(true))
    observeEqualityOfficial(true.equals(1))
    observeEqualityOfficial(1.5.equals(1.5))
    observeEqualityOfficial(1.5f.equals(1.5f))
    observeEqualityOfficial(Double.NaN.equals(Double.NaN))
    observeEqualityOfficial((-0.0).equals(0.0))
    observeEqualityOfficial(127.toByte().equals(127.toByte()))
    observeEqualityOfficial(1.toShort().equals(1.toShort()))
}

private fun caseScalarMemberEqualsOnNullableReceivers() {
    val nc: Char? = 'x'
    observeEqualityOfficial(nc?.equals('x'))
    observeEqualityOfficial(nc?.equals('y'))
    val missing: Char? = null
    observeEqualityOfficial(missing?.equals('x'))
    observeEqualityOfficial((nc as Any?)?.equals('x'))
    val ni: Int? = 5
    observeEqualityOfficial(ni?.equals(5))
    observeEqualityOfficial(ni?.equals(5L))
}

inline fun <T> T.singletonList(): List<T> = listOf(this)
fun effect(label: String) { observeEqualityOfficial(label) }

private fun caseUnitPairValuesMatchKotlinc() {
    val pair = Unit to 1
    observeEqualityOfficial(pair.second)
    observeEqualityOfficial(pair.first)
    observeEqualityOfficial(2 to Unit)
    val effects = effect("left") to effect("right")
    observeEqualityOfficial(effects)
    observeEqualityOfficial(effects.component2())
    observeEqualityOfficial(Unit.singletonList())
}

fun describe(x: String): String = "String"
fun describe(x: Any): String = "Any"
data class Row(val number: Double, val label: String)

private fun caseTypedForDestructuringUsesDeclaredEntryTypes() {
    for ((k: String, v) in listOf("a" to 1)) { observeEqualityOfficial(k + v) }
    for ((k, v: Int) in mapOf("b" to 2)) { observeEqualityOfficial(k + v) }
    for ((k: Any, _: Int) in listOf("c" to 3)) { observeEqualityOfficial(describe(k)) }
    for ((k: Map<String, Int>?, v: Int) in listOf(mapOf("d" to 4) to 5)) {
        observeEqualityOfficial(k?.get("d"))
        observeEqualityOfficial(v)
    }
    for ((n: Any, k) in listOf(Row(6.0, "e"))) {
        observeEqualityOfficial(n === n)
        observeEqualityOfficial(k)
    }
    for ((i: Any, n: Number) in listOf(1000).withIndex()) {
        observeEqualityOfficial(i === i)
        observeEqualityOfficial(n)
    }
}

private fun caseTypedForLoopVariableKeepsBoxedIdentity() {
    for (x: Any in doubleArrayOf(1.0, 2.0)) {
        observeEqualityOfficial(x === x)
        observeEqualityOfficial(x !== x)
    }
    for (n: Number in intArrayOf(1, 2)) {
        observeEqualityOfficial(n === n)
    }
    for (y in longArrayOf(3L)) {
        observeEqualityOfficial(y === y)
    }
}

class Choice(val number: UInt, val bytes: UByteArray)
class Gate {
    var pending: Continuation<UIntArray?>? = null
    suspend fun await(): UIntArray? = suspendCoroutine { pending = it }
    fun release() { pending!!.resume(null) }
}
data class Data(val values: UIntArray, val b: UByte, val s: Byte)
@JvmInline value class Values(val value: UIntArray)
suspend fun forward(gate: Gate): UIntArray? = gate.await()
suspend fun returnsNull(gate: Gate): UIntArray? { gate.await(); return null }
const val MAX: UInt = 4294967295u
private fun caseM17NullableArrayTransportAndUnsignedConstructors() {
    val choice = Choice(4294967295u, ubyteArrayOf(255u)); observeEqualityOfficial(choice.number); observeEqualityOfficial(choice.bytes[0])
    val missing: UIntArray? = null; val erased: Any? = missing; observeEqualityOfficial(erased == null)
    val list = listOf(missing); observeEqualityOfficial(list[0] == null)
    val array = arrayOf<UIntArray?>(null); observeEqualityOfficial(array[0] == null); array[0] = missing; observeEqualityOfficial(array[0] == null)
    val gate = Gate()
    val first: suspend () -> UIntArray? = { forward(gate) }
    val second: suspend () -> UIntArray? = { returnsNull(gate) }
    val completion = object: Continuation<UIntArray?> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<UIntArray?>) { observeEqualityOfficial(result.getOrThrow() == null) }
    }
    first.startCoroutine(completion); gate.release(); second.startCoroutine(completion); gate.release()
    val values = uintArrayOf(4294967295u, 1u)
    val data = Data(values, 255u, -1); observeEqualityOfficial(data); observeEqualityOfficial(data.hashCode())
    observeEqualityOfficial(Values(values)); observeEqualityOfficial(Values(values).hashCode())
    val small: UByte = 255u; observeEqualityOfficial(small.hashCode()); observeEqualityOfficial(MAX)
    try { missing!!; observeEqualityOfficial("bad") } catch (e: NullPointerException) { observeEqualityOfficial("null asserted") }
    val tiny: Byte? = -128; val medium: Short? = 32767; observeEqualityOfficial(tiny); observeEqualityOfficial(medium)
}

private fun caseNullableCollectionAndMapIsNullOrEmptyGuardsMatchKotlinc() {
    val populatedMap: Map<String, Int>? = mapOf("a" to 1)
    observeEqualityOfficial(populatedMap.isNullOrEmpty())
    if (populatedMap.isNullOrEmpty()) {
        observeEqualityOfficial("map-empty")
    } else {
        observeEqualityOfficial(populatedMap.containsKey("a"))
        observeEqualityOfficial(populatedMap["a"])
    }
    val emptyMap: Map<String, Int>? = emptyMap()
    observeEqualityOfficial(emptyMap.isNullOrEmpty())
    val absentMap: Map<String, Int>? = null
    observeEqualityOfficial(absentMap.isNullOrEmpty())
    if (!absentMap.isNullOrEmpty()) observeEqualityOfficial(absentMap.size) else observeEqualityOfficial("absent-null")
    val populatedList: List<Int>? = listOf(1, 2)
    observeEqualityOfficial(populatedList.isNullOrEmpty())
    if (populatedList.isNullOrEmpty()) {
        observeEqualityOfficial("list-empty")
    } else {
        observeEqualityOfficial(populatedList.contains(2))
    }
    val absentList: List<Int>? = null
    observeEqualityOfficial(absentList.isNullOrEmpty())
}

private val outputEnumAndBooleanComparison = mutableListOf<String>()

private fun observeEnumAndBooleanComparison(value: Any?) {
    val text = value.toString()
    outputEnumAndBooleanComparison.add(text)
    println(text)
}

private fun checkEnumAndBooleanComparison(vararg expected: String) {
    check(outputEnumAndBooleanComparison == expected.toList())
}

enum class ComparedEnum { A, B, C }
private fun caseEnumAndBooleanRelationalOperators() {
    outputEnumAndBooleanComparison.clear()
    observeEnumAndBooleanComparison(ComparedEnum.A < ComparedEnum.B)
    observeEnumAndBooleanComparison(ComparedEnum.B <= ComparedEnum.B)
    observeEnumAndBooleanComparison(ComparedEnum.C > ComparedEnum.A)
    observeEnumAndBooleanComparison(ComparedEnum.C >= ComparedEnum.C)
    observeEnumAndBooleanComparison(ComparedEnum.A > ComparedEnum.B)
    observeEnumAndBooleanComparison(ComparedEnum.C <= ComparedEnum.A)
    observeEnumAndBooleanComparison(ComparedEnum.A.compareTo(ComparedEnum.C))
    observeEnumAndBooleanComparison(true < false)
    observeEnumAndBooleanComparison(false < true)
    observeEnumAndBooleanComparison(true > false)
    checkEnumAndBooleanComparison(
        "true", "true", "true", "true", "false",
        "false", "-2", "false", "true", "true"
    )
}

@kotlin.contracts.ExperimentalContracts
private fun contractMarkerFirst(): Int = 17
@kotlin.contracts.ExperimentalExtendedContracts
private fun contractMarkerSecond(): Int = 25

@OptIn(kotlin.contracts.ExperimentalContracts::class)
private fun String?.isContractMarkerAbsent(): Boolean {
    contract { returns(false) implies (this@isContractMarkerAbsent != null) }
    return this == null
}

@OptIn(kotlin.contracts.ExperimentalContracts::class, kotlin.contracts.ExperimentalExtendedContracts::class)
private fun caseBundledExperimentalContractMarkers() {
    println(contractMarkerFirst() + contractMarkerSecond())
    val message: String? = "ordinary"
    if (!message.isContractMarkerAbsent()) println(message.length)
}

data class PropertyPlanFloatingKey(val f: Float, val d: Double)
data class PropertyPlanIntegerKey(val n: Int)
data class PropertyPlanNullableKey(val f: Float?, val d: Double?, val text: String?)
data class PropertyPlanArrayKey(val refs: Array<String?>?, val ints: IntArray?)
data class PropertyPlanNestedKey(val arrays: Array<IntArray>)
data class PropertyPlanUnsignedKey(val u: UInt, val values: UIntArray)

private fun caseDataClassPropertyPlan() {
    val nan = PropertyPlanFloatingKey(Float.NaN, Double.NaN)
    val otherNaN = PropertyPlanFloatingKey(Float.fromBits(0x7FC00123), Double.fromBits(0x7FF8000000000123L))
    println(nan == otherNaN)
    println(nan.hashCode() == otherNaN.hashCode())
    val zero = PropertyPlanFloatingKey(0.0f, 0.0)
    val negativeFloat = PropertyPlanFloatingKey(-0.0f, 0.0)
    val negativeDouble = PropertyPlanFloatingKey(0.0f, -0.0)
    println(zero != negativeFloat)
    println(zero.hashCode() != negativeFloat.hashCode())
    println(zero != negativeDouble)
    println(zero.hashCode() != negativeDouble.hashCode())

    println(PropertyPlanIntegerKey(7) == PropertyPlanIntegerKey(7))
    println(PropertyPlanIntegerKey(7) != PropertyPlanIntegerKey(8))
    println(PropertyPlanIntegerKey(7).hashCode())

    val empty = PropertyPlanNullableKey(null, null, null)
    println(empty == PropertyPlanNullableKey(null, null, null))
    println(empty.hashCode())
    println(empty.equals(null))
    println(PropertyPlanNullableKey(Float.NaN, Double.NaN, "value") == PropertyPlanNullableKey(otherNaN.f, otherNaN.d, "value"))
    println(PropertyPlanNullableKey(0.0f, 0.0, null) != PropertyPlanNullableKey(-0.0f, 0.0, null))

    val refs = arrayOf<String?>("a", null)
    val ints = intArrayOf(1, 2)
    val arrays = PropertyPlanArrayKey(refs, ints)
    println(arrays == PropertyPlanArrayKey(refs, ints))
    println(arrays != PropertyPlanArrayKey(arrayOf<String?>("a", null), ints))
    println(arrays != PropertyPlanArrayKey(refs, intArrayOf(1, 2)))
    println(arrays.hashCode())
    println(PropertyPlanArrayKey(null, null).hashCode())

    val nested = arrayOf(ints)
    println(PropertyPlanNestedKey(nested) == PropertyPlanNestedKey(nested))
    println(PropertyPlanNestedKey(nested) != PropertyPlanNestedKey(arrayOf(ints)))
    println(PropertyPlanNestedKey(nested).hashCode() == 31 + ints.hashCode())

    val unsigned = uintArrayOf(4294967295u, 1u)
    println(PropertyPlanUnsignedKey(4294967295u, unsigned) == PropertyPlanUnsignedKey(4294967295u, unsigned))
    println(PropertyPlanUnsignedKey(4294967295u, unsigned) != PropertyPlanUnsignedKey(4294967295u, uintArrayOf(4294967295u, 1u)))
    println(PropertyPlanUnsignedKey(4294967295u, unsigned).hashCode())
}

private class ComparisonEmissionRank(val rank: Int) : Comparable<ComparisonEmissionRank> {
    override fun compareTo(other: ComparisonEmissionRank): Int {
        println("compare:$rank:${other.rank}")
        return if (rank < other.rank) Int.MIN_VALUE else if (rank > other.rank) Int.MAX_VALUE else 0
    }
}
private class ComparisonEmissionEquality {
    override fun equals(other: Any?): Boolean {
        println("equals")
        return other === this
    }
    override fun hashCode(): Int = 0
}
private fun comparisonEmissionReference(label: String, value: Any?): Any? {
    println(label)
    return value
}
private fun comparisonEmissionPrimitive(label: String, value: Int): Int {
    println(label)
    return value
}
private fun caseComparisonEmissionOrder() {
    val low = ComparisonEmissionRank(1)
    val high = ComparisonEmissionRank(2)
    println(low < high)
    println(high > low)
    println(low <= low)
    println(high >= high)
    println("a" < "b")
    println(false < true)

    val probe = ComparisonEmissionEquality()
    println(comparisonEmissionReference("left-literal-null", probe) == null)
    println(null != comparisonEmissionReference("right-literal-null", probe))
    println(comparisonEmissionReference("left-value-null", probe) == comparisonEmissionReference("right-value-null", null))
    println(comparisonEmissionReference("left-same", probe) === comparisonEmissionReference("right-same", probe))
    val cached: Any = 5
    println(comparisonEmissionPrimitive("left-primitive", 5) === comparisonEmissionReference("right-box", cached))
    println(comparisonEmissionReference("left-box", cached) !== comparisonEmissionPrimitive("right-primitive", 5))
    println(comparisonEmissionPrimitive("left-int", 1000) === comparisonEmissionPrimitive("right-int", 1000))
}

fun main() {
    println("[comparison_emission_order]")
    caseComparisonEmissionOrder()
    println("[bundled_experimental_contract_markers]")
    caseBundledExperimentalContractMarkers()
    println("[enum_and_boolean_relational_operators]")
    caseEnumAndBooleanRelationalOperators()
    println("[identityEqualityBoxesPrimitiveAgainstReferenceOperand]")
    officialEqualityResults.clear()
    caseIdentityEqualityBoxesPrimitiveAgainstReferenceOperand()
    check(officialEqualityResults == listOf(
        "false",
        "true",
        "false",
        "true",
        "true",
        "true",
        "false",
        "true",
        "true",
        "true",
        "true",
        "false",
        "true",
        "true",
        "false",
        "true",
        "false",
        "true",
        "false",
        "false",
        "false",
        "false"
    ))
    println("[identityEqualityBetweenNonNullPrimitivesKeepsValueCompare]")
    officialEqualityResults.clear()
    caseIdentityEqualityBetweenNonNullPrimitivesKeepsValueCompare()
    check(officialEqualityResults == listOf(
        "true",
        "false",
        "true",
        "false",
        "true",
        "true",
        "true",
        "true",
        "true",
        "true"
    ))
    println("[nullableFloatingEqualityPreservesIEEEAndObjectFallbacks]")
    officialEqualityResults.clear()
    caseNullableFloatingEqualityPreservesIEEEAndObjectFallbacks()
    check(officialEqualityResults == listOf(
        "false",
        "true",
        "true",
        "false",
        "true",
        "false",
        "false",
        "true",
        "false",
        "true",
        "true",
        "false",
        "true",
        "false",
        "false",
        "true",
        "true",
        "false",
        "true",
        "false"
    ))
    println("[scalarMemberEqualsBoxesReceiverAndArgument]")
    officialEqualityResults.clear()
    caseScalarMemberEqualsBoxesReceiverAndArgument()
    check(officialEqualityResults == listOf(
        "false",
        "true",
        "true",
        "false",
        "false",
        "false",
        "false",
        "false",
        "true",
        "false",
        "true",
        "true",
        "false",
        "true",
        "true",
        "true",
        "false",
        "true",
        "true"
    ))
    println("[scalarMemberEqualsOnNullableReceivers]")
    officialEqualityResults.clear()
    caseScalarMemberEqualsOnNullableReceivers()
    check(officialEqualityResults == listOf(
        "true",
        "false",
        "null",
        "true",
        "true",
        "false"
    ))
    println("[unitPairValuesMatchKotlinc]")
    officialEqualityResults.clear()
    caseUnitPairValuesMatchKotlinc()
    check(officialEqualityResults == listOf(
        "1",
        "kotlin.Unit",
        "(2, kotlin.Unit)",
        "left",
        "right",
        "(kotlin.Unit, kotlin.Unit)",
        "kotlin.Unit",
        "[kotlin.Unit]"
    ))
    println("[typedForDestructuringUsesDeclaredEntryTypes]")
    officialEqualityResults.clear()
    caseTypedForDestructuringUsesDeclaredEntryTypes()
    check(officialEqualityResults == listOf(
        "a1",
        "b2",
        "Any",
        "4",
        "5",
        "true",
        "e",
        "true",
        "1000"
    ))
    println("[typedForLoopVariableKeepsBoxedIdentity]")
    officialEqualityResults.clear()
    caseTypedForLoopVariableKeepsBoxedIdentity()
    check(officialEqualityResults == listOf(
        "true",
        "false",
        "true",
        "false",
        "true",
        "true",
        "true"
    ))
    println("[m17NullableArrayTransportAndUnsignedConstructors]")
    officialEqualityResults.clear()
    caseM17NullableArrayTransportAndUnsignedConstructors()
    check(officialEqualityResults == listOf(
        "4294967295", "255", "true", "true", "true", "true", "true", "true", "Data(values=UIntArray(storage=[-1, 1]), b=255, s=-1)", "894659", "Values(value=UIntArray(storage=[-1, 1]))", "931", "-1", "4294967295", "null asserted", "-128", "32767"
    ))
    println("[nullableCollectionAndMapIsNullOrEmptyGuardsMatchKotlinc]")
    officialEqualityResults.clear()
    caseNullableCollectionAndMapIsNullOrEmptyGuardsMatchKotlinc()
    check(officialEqualityResults == listOf(
        "false", "true", "1", "true", "true", "absent-null", "false", "true", "true"
    ))
    println("[dataClassPropertyPlan]")
    caseDataClassPropertyPlan()
}
