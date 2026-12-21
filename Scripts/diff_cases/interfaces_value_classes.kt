// DIFF_JVM

private interface Renderer<T> {
    fun render(value: T): String = "[$value]"
}

private class IntRenderer : Renderer<Int>

@JvmInline
value class UserKey(val raw: Int)

private interface KeySource {
    fun key(): UserKey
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

fun caseValueClassGenericDispatch(): String {
    val source: KeySource = FixedKeySource(UserKey(17))
    val values = listOf(source.key())
    return "${values.single().raw}|${values.map { it.raw }.single()}"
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

fun main() {
    println("[interface_default_dispatch] ${caseInterfaceDefaultDispatch()}")
    caseBoxedUnitIdentity()
    caseBoxedBooleanAndCharIdentity()
    caseBoxedEnumSingletonIdentity()
    caseBoxedEnumCollectionsAndWhen()
    caseEnumBoxingAtErasedExtensionReceivers()
    println("[value_class_generic_dispatch] ${caseValueClassGenericDispatch()}")
    println("[erased_comparable_dispatch] ${caseErasedComparableDispatch()}")

    println("[enum_interface_property_list] ${caseEnumInterfacePropertyList()}")
    println("[enum_interface_entry_override]")
    caseEnumInterfaceEntryOverride()
    println("[enum_interface_entry_properties]")
    caseEnumInterfaceEntryProperties()
    println("[enum_entry_and_type_method_dispatch]")
    caseEnumEntryAndTypeMethodDispatch()
    println("[enum_abstract_override_entries]")
    caseEnumAbstractOverrideEntries()
    println("[enum_interface_default_and_callable_reference]")
    caseEnumInterfaceDefaultAndCallableReference()
}
