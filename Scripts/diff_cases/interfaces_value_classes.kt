// DIFF_JVM

import kotlin.properties.Delegates

private interface Renderer<T> {
    fun render(value: T): String = "[$value]"
}

private class IntRenderer : Renderer<Int>

@JvmInline
value class UserKey(val raw: Int)

private interface KeySource {
    fun key(): UserKey
}

abstract class StringSetterBase {
    abstract val x: String
}
interface StringSetterInterface {
    var x: String
}
abstract class AbstractStringIntersection : StringSetterBase(), StringSetterInterface
class ConcreteStringIntersection(override var x: String) : AbstractStringIntersection()

enum class MutableEnum : StringSetterInterface {
    A { override var x: String = "before" }
}

fun assignViaAbstractIntersection(c: AbstractStringIntersection) {
    c.x = "intersection-ok"
}

private fun caseStringSetterAbstractIntersectionAndEnum() {
    println("[string_setter_abstract_intersection_and_enum]")
    val d = ConcreteStringIntersection("fail")
    assignViaAbstractIntersection(d)
    println(d.x)

    val viaInterface: StringSetterInterface = MutableEnum.A
    viaInterface.x = "enum-ok"
    println(viaInterface.x)
}

abstract class NestedGenericStringBase<T : Any> {
    abstract fun convert(input: String): T
}
class NestedGenericStringHolder {
    object Impl : NestedGenericStringBase<String>() {
        override fun convert(input: String): String = input
    }
}
@JvmInline
value class GenericIdentityInitCounterValue<T: Int>(val i: T) {
    init { genericIdentityInitCounter += i }
}
var genericIdentityInitCounter = 0
fun <T> genericIdentityInitId(t: T) = t

private fun case_migrated_bounded_value_class_identity_init_once() {
    val ic = GenericIdentityInitCounterValue(42)
    genericIdentityInitCounter = 0
    genericIdentityInitId(ic)
    println(genericIdentityInitCounter)
}

interface DefaultGetterGreeter {
    val greeting: String
        get() = "Hello"
    fun greet(name: String): String = "$greeting, $name!"
}

class DefaultGetterCustomGreeter : DefaultGetterGreeter {
    override val greeting: String = "Hi"
}

class DefaultGetterOrdinaryGreeter : DefaultGetterGreeter

interface DefaultGetterBaseInterface {
    val baseProp: String
        get() = "baseDefault"
    val overriddenInChild: String
        get() = "baseOverridden"
}

interface DefaultGetterChildInterface : DefaultGetterBaseInterface {
    val childProp: String
        get() = "childDefault"
    override val overriddenInChild: String
        get() = "childOverridden"
}

open class DefaultGetterBaseClass : DefaultGetterChildInterface {
    override val baseProp: String
        get() = "classBaseProp"
}

class DefaultGetterConcreteClass : DefaultGetterBaseClass()

fun defaultGetterReadBase(b: DefaultGetterBaseInterface): String = "${b.baseProp};${b.overriddenInChild}"
fun defaultGetterReadChild(c: DefaultGetterChildInterface): String = c.childProp

private fun case_migrated_interface_default_getter_dispatch() {
    val g1 = DefaultGetterCustomGreeter()
    val g2 = DefaultGetterOrdinaryGreeter()
    println(g1.greet("Alice"))
    println(g2.greet("Bob"))
    println(g1.greeting)
    println(g2.greeting)

    val obj = DefaultGetterConcreteClass()
    println(defaultGetterReadBase(obj))
    println(defaultGetterReadChild(obj))
}

interface RepeatedInterfaceSetterCounter {
    val name: String
    var value: Int
}

class RepeatedInterfaceSetterFirst(override val name: String, override var value: Int) : RepeatedInterfaceSetterCounter
class RepeatedInterfaceSetterSecond(override val name: String, override var value: Int) : RepeatedInterfaceSetterCounter

fun repeatedInterfaceSetterIncrementTwice(counter: RepeatedInterfaceSetterCounter) {
    counter.value = counter.value + 1
    counter.value = counter.value + 1
}

private fun case_migrated_interface_repeated_setter_dispatch() {
    val first: RepeatedInterfaceSetterCounter = RepeatedInterfaceSetterFirst("first", 1)
    val second: RepeatedInterfaceSetterCounter = RepeatedInterfaceSetterSecond("second", 2)
    repeat(3) {
        repeatedInterfaceSetterIncrementTwice(first)
        repeatedInterfaceSetterIncrementTwice(second)
    }
    first.value = 7
    second.value = 8
    println("${first.name}:${first.value}")
    println("${second.name}:${second.value}")
    first.value = second.value + first.name.length
    second.value = first.value - second.name.length
    println(first.value)
    println(second.value)
}

interface CompoundAssignmentRing<T> {
    operator fun times(other: CompoundAssignmentRing<T>): CompoundAssignmentRing<T>
    val value: Int
    val one: CompoundAssignmentRing<T>
}

class CompoundAssignmentMInt(override val value: Int, val m: Int) : CompoundAssignmentRing<CompoundAssignmentMInt> {
    override fun times(other: CompoundAssignmentRing<CompoundAssignmentMInt>) = CompoundAssignmentMInt((value * other.value) % m, m)
    override val one: CompoundAssignmentRing<CompoundAssignmentMInt> get() = CompoundAssignmentMInt(1, m)
}

fun <T> CompoundAssignmentRing<T>.compoundAssignmentPower(p: Int): CompoundAssignmentRing<T> {
    var result = one
    repeat(p) { result *= this }
    return result
}

private fun case_migrated_generic_interface_compound_assignment_itable() {
    println(CompoundAssignmentMInt(4, 7).compoundAssignmentPower(3).value)
}

private fun caseNestedAbstractGenericStringDispatch() {
    println("[nested_abstract_generic_string_dispatch]")
    val b: NestedGenericStringBase<String> = NestedGenericStringHolder.Impl
    println(b.convert("nested-ok"))
}

private class FixedKeySource(private val value: UserKey) : KeySource {
    override fun key(): UserKey = value
}

private interface Ranked : Comparable<Ranked> {
    val rank: Int
    override fun compareTo(other: Ranked): Int = rank.compareTo(other.rank)
}

private class BronzeRank : Ranked { override val rank = 1 }
private class GoldRank : Ranked { override val rank = 3 }

private fun <T : Comparable<T>> maxOfTwo(first: T, second: T): T =
    if (first >= second) first else second

fun caseInterfaceDefaultDispatch(): String {
    val renderer: Renderer<Int> = IntRenderer()
    return renderer.render(42)
}

// KUU-3439: reading the nullable Any? payload from a value class returned via
// a generic lambda must compare the payload with null without reboxing the class.
@JvmInline
value class X(val x: Any?)

fun useX(x: X): String = if (x.x == null) "OK" else "fail: $x"
fun <T> call(fn: () -> T) = fn()

private fun caseNullableValueClassGenericLambdaPayload() {
    println(useX(call { X(null) }))
}

fun caseValueClassGenericDispatch(): String {
    val source: KeySource = FixedKeySource(UserKey(17))
    val values = listOf(source.key())
    return "${values.single().raw}|${values.map { it.raw }.single()}"
}

// KUU-2092: preserve the invariant and contravariant reproducer from Kotlin's
// compiler/testData/codegen/ErasedGenericArgumentbox/bridges/test23.kt (Kotlin 2.3.10).
open class ErasedGenericArgumentFoo(val x: Int)

abstract class ErasedGenericArgumentBase<T> {
    abstract fun bar(x: T)
}

class ErasedGenericArgumentDerived<T : ErasedGenericArgumentFoo> : ErasedGenericArgumentBase<T>() {
    override fun bar(x: T) { }
}

abstract class ErasedGenericArgumentBase2<in T> {
    abstract fun bar(x: T)
}

class ErasedGenericArgumentDerived2<in T : ErasedGenericArgumentFoo> : ErasedGenericArgumentBase2<T>() {
    override fun bar(x: T) { }
}

fun ErasedGenericArgumentbox(): String {
    val d = ErasedGenericArgumentDerived<ErasedGenericArgumentFoo>()
    try {
        val x = (d as ErasedGenericArgumentBase<Any>).bar(Any())
        return "FAIL 1: $x"
    } catch (e: ClassCastException) {}
    val d2 = ErasedGenericArgumentDerived2<ErasedGenericArgumentFoo>()
    try {
        val x = (d2 as ErasedGenericArgumentBase2<Any>).bar(Any())
        return "FAIL 2: $x"
    } catch (e: ClassCastException) {}
    return "OK"
}

fun caseErasedGenericArgument() {
    println(ErasedGenericArgumentbox())
}

// KUU-3598: an unchecked Comparable<Any> cast must still dispatch through the
// ErasedComparableArgumentFoo.compareTo bridge, which checks the erased argument against ErasedComparableArgumentFoo.
class ErasedComparableArgumentFoo(val s: String) : Comparable<ErasedComparableArgumentFoo> {
    override fun compareTo(other: ErasedComparableArgumentFoo) = s.compareTo(other.s)
}

fun caseErasedComparableArgument() {
    val x = ErasedComparableArgumentFoo("1") as Comparable<Any>
    try {
        println("FAIL: ${x.compareTo(2)}")
    } catch (e: ClassCastException) {
        println("OK")
    }
    println(x.compareTo(ErasedComparableArgumentFoo("2")))
}

// KUU-2092: erased argument checks must precede the body and preserve valid calls.
open class ErasedReferenceArgumentToken(val n: Int)
class ErasedReferenceArgumentSubToken(n: Int) : ErasedReferenceArgumentToken(n)
abstract class ErasedReferenceArgumentParent<T> { abstract fun accept(x: T) }
class ErasedReferenceArgumentBounded<T : ErasedReferenceArgumentToken> : ErasedReferenceArgumentParent<T>() {
    var calls = 0
    override fun accept(x: T) { calls++ }
}
class ErasedReferenceArgumentChained<U : ErasedReferenceArgumentToken, T : U> : ErasedReferenceArgumentParent<T>() {
    var calls = 0
    override fun accept(x: T) { calls++ }
}
class ErasedReferenceArgumentUnbounded<T> : ErasedReferenceArgumentParent<T>() {
    var calls = 0
    override fun accept(x: T) { calls++ }
}
interface ErasedReferenceArgumentSink<T> { fun accept(first: T, second: T) }
class ErasedReferenceArgumentNullableSink : ErasedReferenceArgumentSink<ErasedReferenceArgumentToken?> {
    var calls = 0
    override fun accept(first: ErasedReferenceArgumentToken?, second: ErasedReferenceArgumentToken?) { calls++ }
}
class ErasedReferenceArgumentStringSink : ErasedReferenceArgumentSink<String> {
    var text = ""
    override fun accept(first: String, second: String) { text = first + second }
}

fun caseErasedReferenceArgument() {
    val bounded = ErasedReferenceArgumentBounded<ErasedReferenceArgumentSubToken>()
    bounded.accept(ErasedReferenceArgumentSubToken(1))
    val erased = bounded as ErasedReferenceArgumentParent<Any>
    // Check the erased ErasedReferenceArgumentToken bound, not the receiver's ErasedReferenceArgumentSubToken argument.
    erased.accept(ErasedReferenceArgumentToken(2))
    erased.accept(ErasedReferenceArgumentSubToken(3))
    try {
        erased.accept(Any())
        println("FAIL bounded")
    } catch (e: ClassCastException) { println("bounded CCE") }
    println(bounded.calls)

    val chained = ErasedReferenceArgumentChained<ErasedReferenceArgumentToken, ErasedReferenceArgumentSubToken>()
    val erasedChained = chained as ErasedReferenceArgumentParent<Any>
    erasedChained.accept(ErasedReferenceArgumentToken(4))
    try {
        erasedChained.accept(Any())
        println("FAIL chained")
    } catch (e: ClassCastException) { println("chained CCE") }
    println(chained.calls)

    val unbounded = ErasedReferenceArgumentUnbounded<ErasedReferenceArgumentToken>()
    (unbounded as ErasedReferenceArgumentParent<Any?>).accept(Any())
    (unbounded as ErasedReferenceArgumentParent<Any?>).accept(null)
    println(unbounded.calls)

    val nullable = ErasedReferenceArgumentNullableSink()
    val erasedNullable = nullable as ErasedReferenceArgumentSink<Any?>
    erasedNullable.accept(null, ErasedReferenceArgumentToken(5))
    erasedNullable.accept(ErasedReferenceArgumentSubToken(6), null)
    try {
        erasedNullable.accept(Any(), null)
        println("FAIL first")
    } catch (e: ClassCastException) { println("first CCE") }
    try {
        erasedNullable.accept(null, Any())
        println("FAIL second")
    } catch (e: ClassCastException) { println("second CCE") }
    println(nullable.calls)

    val strings = ErasedReferenceArgumentStringSink()
    val erasedStrings = strings as ErasedReferenceArgumentSink<Any>
    erasedStrings.accept("O", "K")
    try {
        erasedStrings.accept("bad", Any())
        println("FAIL string")
    } catch (e: ClassCastException) { println("string CCE") }
    println(strings.text)
}

fun caseErasedComparableDispatch(): String {
    val bronze: Ranked = BronzeRank()
    val gold: Ranked = GoldRank()
    return "${maxOfTwo(bronze, gold).rank}|${bronze < gold}|${gold <= bronze}"
}

fun produceIdentityUnit(): Unit {}
fun produceBoxedIdentityUnit(): Any? = produceIdentityUnit()
fun produceNullableIdentityUnit(): Unit? = produceIdentityUnit()

private fun caseBoxedUnitIdentity() {
    println("[boxed_unit_identity]")
    // JetBrains unit/kt4212.kt: Unit? vs Any? must agree
    if (produceBoxedIdentityUnit() != produceNullableIdentityUnit()) { println("Fail"); return }

    val u: Unit = produceIdentityUnit()
    val ua: Any = u
    val uq: Unit? = produceIdentityUnit()
    println(ua === Unit)
    println(produceBoxedIdentityUnit() == produceNullableIdentityUnit())
    println(uq === Unit)
    println(uq === ua)
    println((u as Any) === (Unit as Any))
    println("OK")
}

private class NullableGenericExtensionScope {
    fun Any?.hashCode(): String = "lexical"
    fun Any?.equals(other: Any?): String = "equal"
    fun Any?.toString(): String = "string"
    fun <T> probe(value: T): String = value.hashCode()
    fun <T> eq(value: T): String = value.equals(null)
    fun <T> string(value: T): String = value.toString()
    fun <T : Any> bounded(value: T): Int = value.hashCode()
    fun <T : Any> realEq(value: T): Boolean = value.equals(value)
    fun <T> safe(value: T): Int? = value?.hashCode()
}

private fun caseNullableGenericExtensionScope() {
    val scope = NullableGenericExtensionScope()
    println(scope.probe<Int?>(null))
    println(scope.probe(42))
    println(scope.eq<Int?>(null))
    println(scope.eq(42))
    println(scope.string<Int?>(null))
    println(scope.string(42))
    println(scope.bounded(42))
    println(scope.realEq(42))
    println(scope.safe<Int?>(null))
    println(scope.safe(42))
}

private class NullableAnySourceValue {
    var stringCalls = 0
    var hashCalls = 0
    var equalsCalls = 0

    override fun toString(): String { stringCalls++; return "value" }
    override fun hashCode(): Int { hashCalls++; return 456 }
    override fun equals(other: Any?): Boolean { equalsCalls++; return true }
}

private fun <T> nullableAnySourceString(value: T): String = value.toString()
private fun <T> nullableAnySourceHash(value: T): Int = value.hashCode()

private fun caseNullableAnySourceDeclarations() {
    val absent: Any? = null
    println(absent.toString())
    println(absent.hashCode())
    println(null.toString())
    val i: Int? = -2147483648
    val l: Long? = 4294967297L
    val d: Double? = -0.0
    val u: UInt? = 4294967295u
    println(nullableAnySourceString(i))
    println(nullableAnySourceHash(i))
    println(nullableAnySourceString(l))
    println(nullableAnySourceHash(l))
    println(nullableAnySourceString(d))
    println(nullableAnySourceHash(d))
    println(nullableAnySourceString(u))
    println(nullableAnySourceHash(u))
    val value = NullableAnySourceValue()
    val erased: Any? = value
    println(nullableAnySourceString(erased))
    println(nullableAnySourceHash(erased))
    println(value.stringCalls)
    println(value.hashCalls)
    println(value.equalsCalls)
    val stringify: (Any?) -> String = Any?::toString
    val hash: (Any?) -> Int = Any?::hashCode
    println(stringify(null))
    println(hash(null))
    println(stringify(42))
    println(hash(42))
}

fun <T> genericHash(value: T): Int = value.hashCode()

private fun caseUnitHashCodeIdentity() {
    val unitHash = Unit.hashCode()
    val erased: Any = Unit
    val erasedHash = erased.hashCode()

    println(unitHash != 0)
    println(unitHash == Unit.hashCode())
    println(unitHash == erasedHash)
    println(unitHash == genericHash(Unit))
    println(0.hashCode() == 0)
}

private fun caseBoxedBooleanAndCharIdentity() {
    println("[boxed_boolean_and_char_identity]")
    fun boolCheck(x: Any) = x === true
    println(boolCheck(true))
    val b: Boolean = true
    val ba: Any = b
    println(ba === b)
    println(ba !== true)

    val c: Char = 'a'
    val ca: Any = c
    println(ca === c)
    println(('\u007F' as Any) === ('\u007F' as Any))
    println(('\u0080' as Any) === ('\u0080' as Any))
}

enum class BoxedIdentityEnum { A, B, C }
enum class OtherBoxedIdentityEnum { A, B }

fun getBoxedIdentityEnumA(): Any = BoxedIdentityEnum.A
fun getOtherIdentityEnumA(): OtherBoxedIdentityEnum = OtherBoxedIdentityEnum.A
fun sameBoxedIdentity(x: Any?, y: Any?) = x === y

private fun caseBoxedEnumSingletonIdentity() {
    println("[boxed_enum_singleton_identity]")
    val e: BoxedIdentityEnum = BoxedIdentityEnum.A
    val e2: BoxedIdentityEnum? = BoxedIdentityEnum.A
    val en: BoxedIdentityEnum? = null
    val a: Any = BoxedIdentityEnum.A
    val nullableA: Any? = BoxedIdentityEnum.A
    val nullableB: Any? = BoxedIdentityEnum.A

    println(a === e)
    println(a === getBoxedIdentityEnumA())          // repeated Any boxing -> sameBoxedIdentity entry
    println(sameBoxedIdentity(BoxedIdentityEnum.A, BoxedIdentityEnum.A))
    println(nullableA === nullableB)
    println(e2 === a)
    println(e2 == a)
    println(en === a)
    println(e2 == null)
    println(en == null)
    println((e as Any) == getOtherIdentityEnumA())  // different enum class -> false
    println(e == a)
    println(e2 == a)
    println(en == a)

    // values()/entries/valueOf resolve to the sameBoxedIdentity entry box
    println(BoxedIdentityEnum.values()[0] === BoxedIdentityEnum.A)
    println(BoxedIdentityEnum.entries[0] === BoxedIdentityEnum.A)
    println(BoxedIdentityEnum.valueOf("A") === BoxedIdentityEnum.A)
}

enum class BoxedEnumCollectionEntry { A, B, C }

private fun caseBoxedEnumCollectionsAndWhen() {
    println("[boxed_enum_collections_and_when]")
    val e: BoxedEnumCollectionEntry = BoxedEnumCollectionEntry.A
    val e2: BoxedEnumCollectionEntry? = BoxedEnumCollectionEntry.A
    val en: BoxedEnumCollectionEntry? = null

    val l = listOf(BoxedEnumCollectionEntry.A, BoxedEnumCollectionEntry.B)
    println(l[0] === BoxedEnumCollectionEntry.A)
    println(l.contains(BoxedEnumCollectionEntry.A))
    println(l.contains(e2))
    println(mapOf(BoxedEnumCollectionEntry.A to 1)[BoxedEnumCollectionEntry.A])
    println(setOf(BoxedEnumCollectionEntry.A, BoxedEnumCollectionEntry.A, BoxedEnumCollectionEntry.B).size)
    println(BoxedEnumCollectionEntry.values()[0] === BoxedEnumCollectionEntry.A)
    println(BoxedEnumCollectionEntry.valueOf("A") === BoxedEnumCollectionEntry.A)
    println(listOf(BoxedEnumCollectionEntry.A) == listOf(BoxedEnumCollectionEntry.A))
    println(listOf(BoxedEnumCollectionEntry.A) == listOf(BoxedEnumCollectionEntry.B))

    println(when (e) { BoxedEnumCollectionEntry.A -> "a"; else -> "other" })
    println(when (e2) { BoxedEnumCollectionEntry.A -> "a"; else -> "other" })
    println(when (en) { BoxedEnumCollectionEntry.A -> "a"; null -> "null"; else -> "other" })
}

enum class BoxedErasedReceiverLevel { O, K }

private fun Any?.dispatchBoxedErasedReceiver(): String {
    when (this) {
        is String -> return this
        is BoxedErasedReceiverLevel -> {
            when (this) {
                BoxedErasedReceiverLevel.O -> return BoxedErasedReceiverLevel.O.name
                BoxedErasedReceiverLevel.K -> return BoxedErasedReceiverLevel.K.name
            }
        }
        else -> return "fail"
    }
}

private fun Any?.describeBoxedErasedReceiver(tag: String = "d"): String = when (this) {
    BoxedErasedReceiverLevel.O -> "O-$tag"
    BoxedErasedReceiverLevel.K -> "K-$tag"
    else -> "other-$tag"
}

private fun BoxedErasedReceiverLevel?.describeNullableBoxedEnumReceiver(): String = when (this) {
    BoxedErasedReceiverLevel.O -> "O-null"
    null -> "is-null"
    else -> "other-null"
}

private fun Any?.isBoxedEnumLevelReceiver(): Boolean = this is BoxedErasedReceiverLevel

private fun caseEnumBoxingAtErasedExtensionReceivers() {
    println("[enum_boxing_erased_extension_receivers]")
    println(BoxedErasedReceiverLevel.O.dispatchBoxedErasedReceiver())
    println(BoxedErasedReceiverLevel.K.dispatchBoxedErasedReceiver())
    println("str".dispatchBoxedErasedReceiver())
    println(null.dispatchBoxedErasedReceiver())
    println(BoxedErasedReceiverLevel.O.describeBoxedErasedReceiver())
    println(BoxedErasedReceiverLevel.O.describeBoxedErasedReceiver("x9"))
    println(BoxedErasedReceiverLevel.O.describeNullableBoxedEnumReceiver())
    val n: BoxedErasedReceiverLevel? = null
    println(n.describeNullableBoxedEnumReceiver())
    println(BoxedErasedReceiverLevel.O.isBoxedEnumLevelReceiver())
    println("s".isBoxedEnumLevelReceiver())
}

interface EnumIfacePropListOfHasCode { val code: Int }
enum class EnumIfacePropListOfSt(override val code: Int) : EnumIfacePropListOfHasCode { OK(200), NF(404) }

private fun caseEnumInterfacePropertyList(): String {
    val codes: List<EnumIfacePropListOfHasCode> = listOf(EnumIfacePropListOfSt.OK, EnumIfacePropListOfSt.NF)
    return codes.map { it.code }.toString()
}

interface EnumIfaceEntryOverrideShape { fun label(): String }
enum class EnumIfaceEntryOverrideSq : EnumIfaceEntryOverrideShape {
    A { override fun label() = "a!" },
    B;
    override fun label(): String = "base"
}

private fun caseEnumInterfaceEntryOverride() {
    val shapes: List<EnumIfaceEntryOverrideShape> = listOf(EnumIfaceEntryOverrideSq.A, EnumIfaceEntryOverrideSq.B)
    println(shapes.map { it.label() })
    val direct: EnumIfaceEntryOverrideShape = EnumIfaceEntryOverrideSq.A
    println(direct.label())
}

interface EnumIfaceEntryPropertyOverrideHasValue { val value: String }
interface EnumIfaceEntryPropertyOverrideMutableValue { var value: String }
enum class EnumIfaceEntryPropertyOverrideInferred : EnumIfaceEntryPropertyOverrideHasValue {
    A { override val value = "inferred" }
}
enum class EnumIfaceEntryPropertyOverrideExplicit : EnumIfaceEntryPropertyOverrideHasValue {
    A { override val value: String = "explicit" }
}
enum class EnumIfaceEntryPropertyOverrideCustom : EnumIfaceEntryPropertyOverrideHasValue {
    A { override val value: String get() = "custom" }
}
enum class EnumIfaceEntryPropertyOverrideMutable : EnumIfaceEntryPropertyOverrideMutableValue {
    A { override var value = "before" }
}

private fun caseEnumInterfaceEntryProperties() {
    println(EnumIfaceEntryPropertyOverrideInferred.A.value)
    println(EnumIfaceEntryPropertyOverrideExplicit.A.value)
    println(EnumIfaceEntryPropertyOverrideCustom.A.value)
    val widened: EnumIfaceEntryPropertyOverrideHasValue = EnumIfaceEntryPropertyOverrideInferred.A
    println(widened.value)
    val mutable = EnumIfaceEntryPropertyOverrideMutable.A
    mutable.value = "after"
    println(mutable.value)
    val mutableInterface: EnumIfaceEntryPropertyOverrideMutableValue = EnumIfaceEntryPropertyOverrideMutable.A
    mutableInterface.value = "interface"
    println(mutableInterface.value)
}

interface EnumInterfaceMethodDispatchI { fun f(): Int }
enum class EnumInterfaceMethodDispatchE : EnumInterfaceMethodDispatchI { A { override fun f() = 1 }, B { override fun f() = 2 } }
enum class EnumInterfaceMethodDispatchF(val k: Int) : EnumInterfaceMethodDispatchI { X(5); override fun f() = k + 1 }
enum class EnumInterfaceMethodDispatchG(val k: Int) : EnumInterfaceMethodDispatchI { P(5) { override fun f() = k + 10 }; override fun f() = -1 }
private fun caseEnumEntryAndTypeMethodDispatch() {
    val i: EnumInterfaceMethodDispatchI = EnumInterfaceMethodDispatchE.B
    println(i.f())
    val j: EnumInterfaceMethodDispatchI = EnumInterfaceMethodDispatchF.X
    println(j.f())
    println(listOf<EnumInterfaceMethodDispatchI>(EnumInterfaceMethodDispatchE.A, EnumInterfaceMethodDispatchG.P).map { it.f() })
}

interface EnumAbstractOverrideEntriesT { fun f(): String }
enum class EnumAbstractOverrideEntriesE : EnumAbstractOverrideEntriesT {
    ENTRY { override fun f() = "entry" },
    OTHER { override fun f() = "other" };
    abstract override fun f(): String
}
private fun caseEnumAbstractOverrideEntries() {
    println(EnumAbstractOverrideEntriesE.ENTRY.f())
    println(EnumAbstractOverrideEntriesE.OTHER.f())
}

private enum class Combined {
    A { override fun toString() = "entry" }, B;
    override fun toString() = "class"
}
private enum class Direct { A; override fun toString() = "direct" }
private enum class EntryOnly { A { override fun toString() = "special" }, B }
private enum class Plain { A }

private fun render(value: Combined) {
    println(value)
    println("$value")
    println(value.toString())
}

private fun caseConcreteEnumStringification() {
    render(Combined.A)
    render(Combined.B)
    println("${Direct.A}:${Direct.A.toString()}")
    println("${EntryOnly.A}:${EntryOnly.A.toString()}")
    println("${EntryOnly.B}:${EntryOnly.B.toString()}")
    println("${Plain.A}:${Plain.A.toString()}")
}

@JvmInline private value class Counter(val raw: ULong)
@JvmInline private value class SignedCounter(val raw: Long)
@JvmInline private value class OtherCounter(val raw: Long)

private fun boxed(counter: Counter): Any = counter
private fun boxedSigned(counter: SignedCounter): Any = counter
private fun erasedCounter(value: Any?): Any? = value

private fun caseBoxedULongValueClassIdentity() {
    val value: Any = boxed(Counter(7uL))
    val primitive: Any = 7uL
    println(value is ULong)
    println(value is Counter)
    println((value as? ULong) == null)
    println((value as? Counter)?.raw)
    println(primitive is ULong)
    println((primitive as? ULong)?.toString())
    val signed = boxedSigned(SignedCounter(Long.MIN_VALUE))
    val unsigned = boxed(Counter(9223372036854775808uL))
    println(signed == erasedCounter(SignedCounter(Long.MIN_VALUE)))
    println(signed != erasedCounter(OtherCounter(Long.MIN_VALUE)))
    println(unsigned == erasedCounter(Counter(9223372036854775808uL)))
    println(unsigned != signed)
    println((signed as SignedCounter).raw == Long.MIN_VALUE)
    println((unsigned as Counter).raw == 9223372036854775808uL)
    println(boxedSigned(SignedCounter(7L)) != erasedCounter(7L))
}

interface EnumInterfaceDefaultsLambdasRefsJ {
    fun g(x: Int): String
    fun h(): String = "h:" + g(0)
}
enum class EnumInterfaceDefaultsLambdasRefsG(val k: Int) : EnumInterfaceDefaultsLambdasRefsJ {
    P(5), Q(9) { override fun h() = "Q-h" };
    override fun g(x: Int) = "$name:${k + x}"
}
fun enumInterfaceDefaultsLambdasRefsCall(fn: (EnumInterfaceDefaultsLambdasRefsJ) -> String, x: EnumInterfaceDefaultsLambdasRefsJ) = fn(x)
private fun caseEnumInterfaceDefaultAndCallableReference() {
    val p: EnumInterfaceDefaultsLambdasRefsJ = EnumInterfaceDefaultsLambdasRefsG.P
    println(p.h())
    val q: EnumInterfaceDefaultsLambdasRefsJ = EnumInterfaceDefaultsLambdasRefsG.Q
    println(q.h())
    println(EnumInterfaceDefaultsLambdasRefsG.P.h())
    val lambda: (EnumInterfaceDefaultsLambdasRefsJ) -> String = { it.g(1) }
    println(lambda(EnumInterfaceDefaultsLambdasRefsG.Q))
    println(enumInterfaceDefaultsLambdasRefsCall(lambda, EnumInterfaceDefaultsLambdasRefsG.P))
    val ref: (EnumInterfaceDefaultsLambdasRefsJ) -> String = EnumInterfaceDefaultsLambdasRefsJ::h
    println(ref(EnumInterfaceDefaultsLambdasRefsG.P))
}


// KUU-3624: Generic value-class payloads must keep their nominal box at erased T boundaries.

@JvmInline
value class Augmented<T : Int>(val x: T) {
    override fun toString(): String = (x + 1).toString()
}

@JvmInline
value class AsAny<T : Any>(val value: T) {
    override fun toString(): String = "AsAny: $value"
}

@JvmInline
value class GenericFloat<T : Float>(val value: T) {
    override fun toString(): String = "GenericFloat: ${value.toString()}"
}

data class AugmentedAndAsAny(val a: Augmented<Int>, val b: AsAny<Int>)
data class NullableAugmented(val value: Augmented<Int>?)

@JvmInline
value class Foo<T : Int>(val value: T) {
    fun asResult(): T = value
}

fun <T> id(value: T): T = value
fun <T> T.idExtension(): T = this

fun <T : Int> testBoxingFromGenericReturn(value: Foo<T>): Boolean {
    id(value)
    id(value).idExtension()
    id(value).asResult()
    val first = id(value)
    val second = id(value).idExtension()
    return first.asResult() == 10 && second.asResult() == 10
}

@JvmInline
value class ComparableFoo<T : Int>(val value: T) : Comparable<ComparableFoo<T>> {
    override fun compareTo(other: ComparableFoo<T>): Int = 10
}

@JvmInline
value class ArrayFoo<T : Int>(val arg: T)

@JvmInline
value class ListFoo<T : String>(val arg: T)

interface IFoo<T> {
    fun echo(value: T): T
}

@JvmInline
value class Tagged<T : Int>(val value: T) {
    override fun toString(): String = "Tagged:$value"
}

class TaggedEcho : IFoo<Tagged<Int>> {
    override fun echo(value: Tagged<Int>): Tagged<Int> = value
}

fun <T> throughGenericInterface(foo: IFoo<T>, value: T): T = foo.echo(value)
fun <T> genericString(value: T): String = "$value"

private fun genericValueClassBoxingResult(): String {
    var failures = ""
    val augmented = Augmented(0)
    if ("$augmented" != "1") failures += "Fail 1: $augmented; "
    val asAny = AsAny(42)
    if ("$asAny" != "AsAny: 42") failures += "Fail 2: $asAny; "
    if ("$augmented and ${Augmented(1)}" != "1 and 2") failures += "Fail 3; "
    val pair = AugmentedAndAsAny(augmented, asAny)
    if (pair.toString() != "AugmentedAndAsAny(a=1, b=AsAny: 42)") failures += "Fail 4: $pair; "
    val nullableValueClass = NullableAugmented(null)
    if (nullableValueClass.toString() != "NullableAugmented(value=null)") failures += "Fail 5: $nullableValueClass; "

    if (genericString(GenericFloat(1.25f)) != "GenericFloat: 1.25") failures += "Fail 6; "

    if (!testBoxingFromGenericReturn(Foo(10))) failures += "Fail 7; "

    val comparable: Comparable<ComparableFoo<Int>> = ComparableFoo(42)
    if (comparable.compareTo(ComparableFoo(1)) != 10) failures += "Fail 8; "

    var sum = 0
    for (value in arrayOf(ArrayFoo(1), ArrayFoo(2))) sum += value.arg
    if (sum != 3) failures += "Fail 9; "

    var text = ""
    for (value in listOf(ListFoo("abc"), ListFoo("def"))) text += value.arg
    if (text != "abcdef") failures += "Fail 10; "

    val tagged = throughGenericInterface(TaggedEcho(), Tagged(7))
    if ("$tagged" != "Tagged:7") failures += "Fail 11: $tagged; "

    // KUU-3950: member reads on tagged `V<T : Int>` elements arriving
    // through erased container boundaries must unwrap to the payload
    // before the claim-site checkcast — a nominal `V` tag there throws.
    val arrayIndexed = arrayOf(ArrayFoo(3), ArrayFoo(4))[1]
    if (arrayIndexed.arg != 4) failures += "Fail 12; "

    var listSum = 0
    for (value in listOf(ArrayFoo(5), ArrayFoo(6))) listSum += value.arg
    if (listSum != 11) failures += "Fail 13; "

    val listIndexed = listOf(ArrayFoo(7), ArrayFoo(8))[0]
    if (listIndexed.arg != 7) failures += "Fail 14; "

    return if (failures.isEmpty()) "OK" else failures
}

private fun caseGenericValueClassBoxing() {
    val result = genericValueClassBoxingResult()
    check(result == "OK") { result }
    println("[generic_value_class_boxing] $result")
}

// KUU-2104: resolve the more specific member return after an intersection smart cast.
interface IntersectionWideMember {
    fun foo(): Any?
}

interface IntersectionNarrowMember {
    fun foo(): String
}

fun intersectionMemberDispatch(x: Any?): String {
    if (x is IntersectionWideMember) {
        val k = x.foo()
        if (k != "OK") return "fail 1"
    }

    if (x is IntersectionNarrowMember) {
        val k = x.foo()
        if (k.length != 2) return "fail 2"
    }

    if (x is IntersectionWideMember && x is IntersectionNarrowMember) {
        return x.foo()
    }

    return "fail 4"
}

// KUU-1251: inherited methods must dispatch to anonymous-class property overrides.
private fun caseAnonymousAbstractCollectionInheritedMembers() {
    val list = object : AbstractList<Int>() {
        override val size = 2
        override fun get(index: Int) = index * 10
    }
    println(list.size)
    println(list[1])
    println(list)
    println(list.indexOf(10))
    println(list.lastIndexOf(0))
    println(list.subList(1, 2))
    val baseList: AbstractList<Int> = list
    println(baseList.size)
    println(baseList.indexOf(10))
    val erasedList: Any = list
    println(erasedList)

    val collection = object : AbstractCollection<Int>() {
        override val size: Int get() = 2
        override fun iterator(): Iterator<Int> = listOf(3, 4).iterator()
    }
    println(collection)
    println(collection.contains(4))
    println(collection.isEmpty())

    val set = object : AbstractSet<Int>() {
        override val size = 2
        override fun iterator(): Iterator<Int> = listOf(5, 6).iterator()
    }
    println(set)
    println(set.contains(6))
    val baseSet: AbstractSet<Int> = set
    println(baseSet.size)

    val map = object : AbstractMap<String, Int>() {
        override val entries: Set<Map.Entry<String, Int>>
            get() = mapOf("a" to 7, "b" to 8).entries
    }
    println(map)
    println(map.size)
    println(map["b"])
    println(map.containsKey("a"))
    val baseMap: AbstractMap<String, Int> = map
    println(baseMap.entries.size)
    val erasedMap: Any = map
    println(erasedMap)
}

private abstract class AnonymousAccessorBase {
    abstract val size: Int
    abstract var value: Int
    fun describe(): Int = size + value
}
private abstract class AnonymousAccessorMiddle : AnonymousAccessorBase()
private fun caseAnonymousInheritedPropertyAccessors() {
    val instance = object : AnonymousAccessorMiddle() {
        override val size = 2
        override var value = 10
    }
    val base: AnonymousAccessorBase = instance
    println(base.size)
    println(base.value)
    println(base.describe())
    base.value = 20
    println(instance.value)
    println(base.describe())
    val computed: AnonymousAccessorBase = object : AnonymousAccessorMiddle() {
        override val size: Int get() = 3
        override var value: Int
            get() = stored
            set(v) { stored = v * 2 }
        private var stored = 4
    }
    println(computed.describe())
    computed.value = 5
    println(computed.describe())
}

private fun caseIntersectionSmartCastMemberDispatch() {
    val result = intersectionMemberDispatch(object : IntersectionWideMember, IntersectionNarrowMember {
        override fun foo() = "OK"
    })
    check(result == "OK") { result }
    println("[intersection_smartcast_member_dispatch] $result")
}

// KUU-2048: varargs must be packed once per entry, with ordinary call semantics.
enum class Choice(val label: String, private vararg val targets: Int) {
    EMPTY("empty"), ONE("one", 1), MANY("many", 1, 2, 3);
    fun array(): IntArray = targets
}

enum class Words(vararg val words: String) {
    EMPTY, ONE("one"), MANY("a", "b", "c"),
    SPREAD(*arrayOf("s", "t")), NAMED(words = arrayOf("n", "m"))
}

enum class Boxes(vararg val items: Any) {
    MIXED(7, "text", true)
}

enum class Defaults(val label: String, vararg val items: Int = intArrayOf(4, 5)) {
    DEFAULT("default"), EMPTY("empty", *intArrayOf()),
    SPREAD("spread", 1, *intArrayOf(2, 3), 4), NAMED(items = intArrayOf(6, 7), label = "named")
}

object SourceArrays {
    val ints = intArrayOf(8, 9)
    val words = arrayOf("u", "v")
}
enum class Copies(vararg val items: Int = SourceArrays.ints) {
    DEFAULT, OTHER_DEFAULT, SPREAD(*SourceArrays.ints), NAMED(items = SourceArrays.ints)
}
enum class ReferenceCopies(vararg val items: String) {
    SPREAD(*SourceArrays.words), NAMED(items = SourceArrays.words)
}

var calls = 0
fun next(): Int { calls++; return calls }
enum class Ordered(val first: Int, vararg val items: Int, val last: Int = first + items.size) {
    A(next(), next(), next()), B(items = intArrayOf(next(), next()), first = next());
    val snapshot = calls
    init { println("init:$first:${items.size}:$last:$snapshot") }
}

private fun caseEnumEntryVarargConstructor() {
    println(Choice.EMPTY.array().size)
    println(Choice.ONE.array().joinToString())
    val array = Choice.MANY.array()
    println(array.joinToString())
    println(array === Choice.MANY.array())
    array[1] = 9
    println(Choice.MANY.array().joinToString())
    println(Words.EMPTY.words.size)
    println(Words.ONE.words.joinToString())
    println(Words.MANY.words.joinToString())
    println(Words.SPREAD.words.joinToString())
    println(Words.NAMED.words.joinToString())
    println(Words.MANY.words === Words.MANY.words)
    println(Boxes.MIXED.items.joinToString())
    println(Defaults.DEFAULT.items.joinToString())
    println(Defaults.EMPTY.items.size)
    println(Defaults.SPREAD.items.joinToString())
    println(Defaults.NAMED.items.joinToString())
    println(Copies.DEFAULT.items === SourceArrays.ints)
    println(Copies.DEFAULT.items === Copies.OTHER_DEFAULT.items)
    println(Copies.SPREAD.items === SourceArrays.ints)
    println(Copies.NAMED.items === SourceArrays.ints)
    SourceArrays.ints[0] = 10
    println(Copies.DEFAULT.items.joinToString())
    println(Copies.SPREAD.items.joinToString())
    println(Copies.NAMED.items.joinToString())
    println(ReferenceCopies.SPREAD.items === SourceArrays.words)
    println(ReferenceCopies.NAMED.items === SourceArrays.words)
    println(calls)
    println(Ordered.A.items.joinToString())
    println(Ordered.B.items.joinToString())
    println(Ordered.A.first)
    println(Ordered.B.first)
    println(calls)
    println(Ordered.A.items === Ordered.A.items)
}

// KUU-3670 regression adapted from Kotlin 2.4.20 bridges/test20.kt.
open class BridgeGetterA<T> {
    val s: T = "zzz" as T
}

interface BridgeGetterC {
    val s: String
}

class BridgeGetterB : BridgeGetterC, BridgeGetterA<String>()

class BridgeGetterData(val x: Int)

fun BridgeGetterbox(): String {
    val b = BridgeGetterB()
    try {
        val s = (b as BridgeGetterA<BridgeGetterData>).s
        return "FAIL: ${s.x}"
    } catch (e: ClassCastException) {
        return "OK"
    }
}

@JvmInline value class NumberValue(val value: Int)
@JvmInline value class DoubleValue(val value: Double)
@JvmInline value class MaybeValue(val value: String?)
class Payload(val text: String)
@JvmInline value class RefValue(val value: Payload)
@JvmInline value class GenericText<T : String>(val value: T)

interface NumberService<T> { fun number(value: T, suffix: String = "!"): String }
class NumberImpl : NumberService<NumberValue> {
    override fun number(value: NumberValue, suffix: String): String = value.value.toString() + suffix
}
interface DoubleService<T> { fun double(value: T, suffix: String = "!"): String }
class DoubleImpl : DoubleService<DoubleValue> {
    override fun double(value: DoubleValue, suffix: String): String = value.value.toString() + suffix
}
interface MaybeService<T> { fun maybe(value: T, suffix: String = "!"): String }
class MaybeImpl : MaybeService<MaybeValue> {
    override fun maybe(value: MaybeValue, suffix: String): String = (value.value ?: "null") + suffix
}
interface RefService<T> { fun reference(value: T, suffix: String = "!"): String }
class RefImpl : RefService<RefValue> {
    override fun reference(value: RefValue, suffix: String): String = value.value.text + suffix
}
interface StringService<T> { fun text(value: T, suffix: String = "!"): String }
class StringImpl : StringService<String> {
    override fun text(value: String, suffix: String): String = value + suffix
}
interface GenericService<T> { fun generic(value: T, suffix: String = "!"): String }
class GenericImpl : GenericService<GenericText<String>> {
    override fun generic(value: GenericText<String>, suffix: String): String = value.value + suffix
}
fun caseKuu3617GenericInterfaceValueClassBackings() {
    val number: NumberService<NumberValue> = NumberImpl()
    println(NumberImpl().number(NumberValue(42)))
    println(number.number(NumberValue(42)))
    val double: DoubleService<DoubleValue> = DoubleImpl()
    println(DoubleImpl().double(DoubleValue(-0.0)))
    println(double.double(DoubleValue(-0.0)))
    val maybe: MaybeService<MaybeValue> = MaybeImpl()
    println(MaybeImpl().maybe(MaybeValue(null)))
    println(maybe.maybe(MaybeValue("X")))
    val reference: RefService<RefValue> = RefImpl()
    println(RefImpl().reference(RefValue(Payload("R"))))
    println(reference.reference(RefValue(Payload("R"))))
    val string: StringService<String> = StringImpl()
    println(StringImpl().text("S"))
    println(string.text("S"))
    val generic: GenericService<GenericText<String>> = GenericImpl()
    println(GenericImpl().generic(GenericText("G")))
    println(generic.generic(GenericText("G")))
}

fun caseBridgeGetter() {
    println(BridgeGetterbox())
}

// KUU-3670 regression adapted from Kotlin 2.4.20 bridges/test21.kt.
open class BridgeNullablePropertyBase<T> {
    open var x: T? = null
}

open class BridgeNullablePropertyDerived : BridgeNullablePropertyBase<String>()

class BridgeNullablePropertyData(val x: Int)

fun BridgeNullablePropertygarble(d: BridgeNullablePropertyDerived) {
    (d as BridgeNullablePropertyBase<BridgeNullablePropertyData>).x = BridgeNullablePropertyData(42)
}

fun BridgeNullablePropertybox(): String {
    val d = BridgeNullablePropertyDerived()
    BridgeNullablePropertygarble(d)
    try {
        val x = d.x
        return "FAIL: ${x?.length}"
    } catch (e: ClassCastException) {
        return "OK"
    }
}

fun caseBridgeNullableProperty() {
    println(BridgeNullablePropertybox())
}

// KUU-3172 regression adapted from Kotlin 2.4.20 bridges/test22.kt.
open class BridgePrimitiveBase<T> {
    open fun foo(x: T): Int = 42
}

open class BridgePrimitiveDerived : BridgePrimitiveBase<Int>() {
    override fun foo(x: Int) = x
}

class BridgePrimitiveData(val s: String)

fun BridgePrimitivebox(): String {
    val d = BridgePrimitiveDerived()
    try {
        val x = (d as BridgePrimitiveBase<BridgePrimitiveData>).foo(BridgePrimitiveData("zzz"))
        return "FAIL: $x"
    } catch (e: ClassCastException) {
        return "OK"
    }
}

fun caseBridgePrimitive() {
    println(BridgePrimitivebox())
}

// KUU-3172: primitive parameters of generic-base overrides must checkcast
// the erased argument in the dispatch bridge; wrong types must throw
// ClassCastException while correct-type calls still dispatch.
open class BridgeVariantsBase<T> { open fun foo(x: T): Int = 42 }
open class BridgeVariantsLongB<T> { open fun foo(x: T): Long = 0L }
class BridgeVariantsDLong : BridgeVariantsLongB<Long>() { override fun foo(x: Long) = x }
class BridgeVariantsDBool : BridgeVariantsBase<Boolean>() { override fun foo(x: Boolean) = if (x) 1 else 0 }
class BridgeVariantsDDouble : BridgeVariantsBase<Double>() { override fun foo(x: Double) = x.toInt() }
class BridgeVariantsData(val s: String)

fun BridgeVariantsbox(): String {
    try {
        (BridgeVariantsDLong() as BridgeVariantsLongB<BridgeVariantsData>).foo(BridgeVariantsData("a"))
        return "FAIL-long"
    } catch (e: ClassCastException) {}
    try {
        (BridgeVariantsDBool() as BridgeVariantsBase<BridgeVariantsData>).foo(BridgeVariantsData("b"))
        return "FAIL-bool"
    } catch (e: ClassCastException) {}
    try {
        (BridgeVariantsDDouble() as BridgeVariantsBase<BridgeVariantsData>).foo(BridgeVariantsData("c"))
        return "FAIL-double"
    } catch (e: ClassCastException) {}
    val l: BridgeVariantsLongB<Long> = BridgeVariantsDLong()
    if (l.foo(37L) != 37L) return "FAIL-dispatch-long"
    val b: BridgeVariantsBase<Boolean> = BridgeVariantsDBool()
    if (b.foo(true) != 1) return "FAIL-dispatch-bool"
    return "OK"
}

fun caseBridgeVariants() {
    println(BridgeVariantsbox())
}

// KUU-1254: synthesized value-class rendering must retain nominal identity.
@JvmInline value class VC(val v: Int)
@JvmInline value class VC2(val v: Int) { override fun toString() = "custom$v" }
@JvmInline value class WS(val s: String)
@JvmInline value class Meters(val v: Double)
@JvmInline value class Maybe(val v: Int?)
class Outer {
    @JvmInline value class Nested(val n: Int)
}
data class Holder(val value: VC)
private fun caseValueClassSynthesizedToString() {
    println(VC(5))
    println(VC(5).toString())
    println(VC2(5))
    println(WS("abc"))
    println(listOf(VC(1), VC(2)))
    println("template=${VC(6)}")
    val erased: Any = VC(7)
    println(erased.toString())
    println("$erased")
    println(Meters(1.5))
    println(Maybe(null))
    println(Maybe(9))
    println(Outer.Nested(8))
    println(Holder(VC(10)))
    println(VC(5) == VC(5))
    println(VC(5).hashCode())
}

fun main() {
    println("[value_class_synthesized_to_string]")
    caseValueClassSynthesizedToString()
    println("[generic_property_getter_erasure]")
    caseBridgeGetter()
    println("[generic_nullable_property_erasure]")
    caseBridgeNullableProperty()
    println("[kuu3617_generic_interface_value_class_backings]")
    caseKuu3617GenericInterfaceValueClassBackings()
    println("[generic_primitive_vtable_argument]")
    caseBridgePrimitive()
    println("[generic_primitive_vtable_variants]")
    caseBridgeVariants()

    println("[nested_generic_itable_dispatch]")
    caseNestedGenericItableDispatch()
    println("[custom_mutable_entry_interface_dispatch]")
    caseCustomMutableEntryInterfaceDispatch()
    println("[interface_default_block_body]")
    caseInterfaceDefaultBlockBody()
    println("[cast_initializer_keeps_original_interface_dispatch]")
    caseCastInitializerKeepsOriginalInterfaceDispatch()
    println("[nested_foreach_preserves_class_receiver]")
    caseNestedForeachPreservesClassReceiver()
    println("[interface_default_dispatch] ${caseInterfaceDefaultDispatch()}")
    caseBoxedUnitIdentity()
    println("[unit_hashcode_identity]")
    caseUnitHashCodeIdentity()
    println("[nullable_generic_extension_scope]")
    caseNullableGenericExtensionScope()
    println("[nullable_any_source_declarations]")
    caseNullableAnySourceDeclarations()
    caseBoxedBooleanAndCharIdentity()
    caseBoxedEnumSingletonIdentity()
    caseBoxedEnumCollectionsAndWhen()
    caseEnumBoxingAtErasedExtensionReceivers()
    println("[value_class_generic_dispatch] ${caseValueClassGenericDispatch()}")
    println("[nullable_value_class_generic_lambda_payload]")
    caseNullableValueClassGenericLambdaPayload()
    println("[boxed_ulong_value_class_identity]")
    caseBoxedULongValueClassIdentity()
    println("[erased_comparable_dispatch] ${caseErasedComparableDispatch()}")
    println("[erased_generic_argument_checks]")
    caseErasedGenericArgument()
    println("[erased_comparable_argument_checks]")
    caseErasedComparableArgument()
    println("[erased_reference_argument_controls]")
    caseErasedReferenceArgument()
    caseStringSetterAbstractIntersectionAndEnum()
    caseNestedAbstractGenericStringDispatch()
    println("[anonymous_abstract_collection_inherited_members]")
    caseAnonymousAbstractCollectionInheritedMembers()
    println("[kuu_2943_delegated_var_restricted_set]")
    caseKuu2943RestrictedDelegatedSetter()
    println("[anonymous_inherited_property_accessors]")
    caseAnonymousInheritedPropertyAccessors()
    println("[migrated_bounded_value_class_identity_init_once]")
    case_migrated_bounded_value_class_identity_init_once()
    println("[migrated_interface_default_getter_dispatch]")
    case_migrated_interface_default_getter_dispatch()
    println("[migrated_interface_repeated_setter_dispatch]")
    case_migrated_interface_repeated_setter_dispatch()
    println("[migrated_generic_interface_compound_assignment_itable]")
    case_migrated_generic_interface_compound_assignment_itable()

    println("[enum_interface_property_list] ${caseEnumInterfacePropertyList()}")
    println("[enum_interface_entry_override]")
    caseEnumInterfaceEntryOverride()
    println("[enum_interface_entry_properties]")
    caseEnumInterfaceEntryProperties()
    println("[concrete_enum_stringification]")
    caseConcreteEnumStringification()
    println("[enum_entry_and_type_method_dispatch]")
    caseEnumEntryAndTypeMethodDispatch()
    println("[enum_abstract_override_entries]")
    caseEnumAbstractOverrideEntries()
    println("[enum_interface_default_and_callable_reference]")
    caseEnumInterfaceDefaultAndCallableReference()
    caseGenericValueClassBoxing()
    caseIntersectionSmartCastMemberDispatch()
    println("[enum_entry_vararg_constructor]")
    caseEnumEntryVarargConstructor()
    println("[kuu2311_generic_base_getter]")
    case_kuu2311_generic_base_getter()
}

open class A {
    public var K: String by Delegates.observable("O") { prop, old, new -> }
        protected set
}
class B : A() {
    init { K = "K" }
}
class C : A() {
    init { this.K = "thisK" }
}

open class P {
    var V: String by Delegates.observable("") { prop, old, new -> }
        private set

    init { V = "pv" }

    fun bump() { V += "!" }
}

var T: String by Delegates.observable("") { prop, old, new -> }
    private set

private fun caseKuu2943RestrictedDelegatedSetter() {
    val b = B()
    println(b.K)
    println(C().K)
    val p = P()
    println(p.V)
    p.bump()
    println(p.V)
    T = "tv"
    println(T)
}

private interface GenericProbe {
    fun <T> probe(values: List<T>): Int = 1
    fun <T> transform(operation: (T) -> T): Int = 2
}

private class DefaultProbe : GenericProbe

private class CustomProbe : GenericProbe {
    override fun <T> probe(values: List<T>): Int = 7
    fun <T> probe(values: Set<T>): Int = 9
    override fun <T> transform(operation: (T) -> T): Int = 8
}

private interface GenericContainer<T> {
    fun inspect(values: List<T>): Int = 3
}

private class IntContainer : GenericContainer<Int> {
    override fun inspect(values: List<Int>): Int = 11
}

private fun caseNestedGenericItableDispatch() {
    val original: GenericProbe = DefaultProbe()
    val custom: GenericProbe = CustomProbe()
    val container: GenericContainer<Int> = IntContainer()
    println(original.probe(listOf(2)))
    println(custom.probe(listOf(2)))
    println(custom.transform<Int> { it })
    println(CustomProbe().probe(setOf(2)))
    println(container.inspect(listOf(2)))
}

private class CustomEntry(override val key: String, initial: Int) : MutableMap.MutableEntry<String, Int> {
    override val value: Int get() = stored
    private var stored: Int = initial
    override fun setValue(newValue: Int): Int {
        val old = stored
        stored = newValue
        return old
    }
}

private class GenericEntry<K, V>(override val key: K, initial: V) : MutableMap.MutableEntry<K, V> {
    override val value: V get() = stored
    private var stored: V = initial
    override fun setValue(newValue: V): V {
        val old = stored
        stored = newValue
        return old
    }
}

private fun <K, V> replace(entry: MutableMap.MutableEntry<K, V>, value: V): V = entry.setValue(value)

private class ThrowingEntry : MutableMap.MutableEntry<String, Int> {
    override val key: String = "throwing"
    override val value: Int = 10
    override fun setValue(newValue: Int): Int = throw IllegalArgumentException("cannot replace")
}

private fun caseCustomMutableEntryInterfaceDispatch() {
    val entry: MutableMap.MutableEntry<String, Int> = CustomEntry("custom", 1)
    println(entry.key)
    println(entry.value)
    println(entry.setValue(4))
    println(entry.value)
    println(replace(entry, 9))
    println(entry.value)
    val concrete = CustomEntry("concrete", 2)
    println(concrete.setValue(5))
    println(concrete.value)
    val nullable: MutableMap.MutableEntry<String?, String?> = GenericEntry(null, "before")
    println(nullable.key)
    println(replace(nullable, null))
    println(nullable.value)
    println(nullable.setValue("after"))
    println(nullable.value)
    val map = mutableMapOf("runtime" to 3)
    val runtime: MutableMap.MutableEntry<String, Int> = map.entries.iterator().next()
    println(replace(runtime, 8))
    println(runtime.value)
    println(map["runtime"])
    val readonly: Map.Entry<String, Int> = runtime
    println(readonly.key)
    println(readonly.value)
    val throwing: MutableMap.MutableEntry<String, Int> = ThrowingEntry()
    try {
        replace(throwing, 11)
        println("not thrown")
    } catch (error: IllegalArgumentException) {
        println("caught")
    }
    println(throwing.value)
}

private interface DefaultBlockInterface {
    fun f(): Int { return 1 }
}
private class DefaultBlockImplementation : DefaultBlockInterface

private fun caseInterfaceDefaultBlockBody() {
    println(DefaultBlockImplementation().f())
}

// KUU-2091: Adapted from Kotlin 2.3.10 compiler/testData/codegen/castInitializerResult/bridges/test4.kt.
private interface CastBridgeAny {
    fun foo(): Any
}

private interface CastBridgeInt {
    fun foo(): Int
}

private open class CastBridgeBase {
    fun foo(): Int = 42
}

private open class CastBridgeChild : CastBridgeBase(), CastBridgeAny, CastBridgeInt

private fun castInitializerResult(): String {
    val z: CastBridgeAny = CastBridgeChild()
    val y: CastBridgeInt = z as CastBridgeInt
    val res1 = z.foo().toString()
    if (res1 != "42") return "FAIL 1: $res1"
    val res2 = y.foo().toString()
    if (res2 != "42") return "FAIL 2: $res2"
    return "OK"
}

private fun caseCastInitializerKeepsOriginalInterfaceDispatch() {
    println(castInitializerResult())
}

private interface Expr { fun <R> accept(v: Visitor<R>): R }
private interface Visitor<R> { fun visit(e: Literal): R }
private class Literal(val n: Int) : Expr { override fun <R> accept(v: Visitor<R>): R = v.visit(this) }

private class Printer : Visitor<String> {
    override fun visit(e: Literal): String = e.n.toString()

    fun show(vararg exprs: Expr): String = StringBuilder().run {
        exprs.forEach { append(it.accept(this@Printer)) }
        toString()
    }

    fun showWithLocalPrinter(vararg exprs: Expr): String = StringBuilder().run {
        val printer = this@Printer
        exprs.forEach { append(it.accept(printer)) }
        toString()
    }
}

private fun caseNestedForeachPreservesClassReceiver() {
    val printer = Printer()
    val literal = Literal(3)
    println(literal.accept(printer))
    println(printer.showWithLocalPrinter(literal))
    println(printer.show(literal))
}

fun box() = Class().printSome()

public abstract class AbstractClass<T> {
    public fun printSome() : T = some

    public abstract val some: T
}

public class Class: AbstractClass<String>() {
    public override val some: String
        get() = "OK"
}

abstract class MinimalBase<T> {
    abstract val value: T
    fun read(): T = value
}

class MinimalDerived : MinimalBase<String>() {
    override val value: String get() = "OK"
}

abstract class GenericBase<T> {
    abstract val value: T
}

class GenericDerived : GenericBase<String>() {
    override val value: String get() = "generic"
}

abstract class StringBase {
    abstract val value: String
    fun read(): String = value
}

class StringDerived : StringBase() {
    override val value: String get() = "non-generic"
}

private fun case_kuu2311_generic_base_getter() {
    print(box())
    print("|")
    print(MinimalDerived().read())
    print("|")
    print(GenericDerived().value)
    print("|")
    print(StringDerived().read())
}
