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

private fun boxed(counter: Counter): Any = counter

private fun caseBoxedULongValueClassIdentity() {
    val value: Any = boxed(Counter(7uL))
    val primitive: Any = 7uL
    println(value is ULong)
    println(value is Counter)
    println((value as? ULong) == null)
    println((value as? Counter)?.raw)
    println(primitive is ULong)
    println((primitive as? ULong)?.toString())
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
    println("[value_class_generic_dispatch] ${caseValueClassGenericDispatch()}")
    println("[boxed_ulong_value_class_identity]")
    caseBoxedULongValueClassIdentity()
    println("[erased_comparable_dispatch] ${caseErasedComparableDispatch()}")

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
}
