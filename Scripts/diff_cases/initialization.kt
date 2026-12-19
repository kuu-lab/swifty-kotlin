import java.nio.charset.Charset
import kotlin.enums.EnumEntries
import kotlin.enums.enumEntries

private val initializationEvents = mutableListOf<String>()

private fun recordInitialization(name: String): String {
    initializationEvents += name
    return name
}

private val firstValue = recordInitialization("first")
private val secondValue = recordInitialization("second")

private object InitializationHolder {
    val value = recordInitialization("object")
}

private val thirdValue = recordInitialization("third:${InitializationHolder.value}")

private val classInitializationEvents = mutableListOf<String>()

private open class InitializationBase {
    init { classInitializationEvents += "base" }
}

private class InitializationChild : InitializationBase() {
    init { classInitializationEvents += "child" }
}

private fun caseTopLevelInitialization(): String = listOf(firstValue, secondValue, thirdValue).joinToString("|")

private fun caseSuperclassInitializationOrder(): String {
    classInitializationEvents.clear()
    InitializationChild()
    return classInitializationEvents.joinToString(",")
}

private val branchInitA = if (1 > 2) 1 else 2
private val branchInitB = if (1 < 2) 3 else 4
private val branchInitC = when {
    branchInitA > branchInitB -> 100
    branchInitA < branchInitB -> 200
    else -> 300
}
private var branchInitD = if (branchInitC == 200) branchInitA * branchInitB else 0

private fun caseTopLevelIfInitializersRuntime() {
    println(branchInitA)
    println(branchInitB)
    println(branchInitC)
    if (branchInitA < branchInitB) {
        branchInitD = branchInitD + 1
    } else {
        branchInitD = branchInitD - 1
    }
    println(branchInitD)
}

private val branchInitText = if (1 > 2) "gt" else "eq"
private val branchInitTextLength = branchInitText.length

private fun caseTopLevelStringPropertyReadRuntime() {
    println(branchInitText.length)
    println(branchInitText)
    println(branchInitTextLength)
}

private open class ObjectCtorBase(val v: Int)
private object ObjectCtorChild : ObjectCtorBase(7)
private fun caseNamedObjectSuperCtorArgs() = (ObjectCtorChild.v).toString()

private open class ObjectNoArgBase {
    val answer: Int = 42
    open fun describe(): String = "Fixed(" + answer + ")"
}
private object ObjectNoArgChild : ObjectNoArgBase()
private fun caseNamedObjectNoCtorArgs() {
    println(ObjectNoArgChild.answer)
    println(ObjectNoArgChild.describe())
}

private open class ObjectOverloadBase {
    val label: String
    constructor(v: Int) { label = "int:" + v }
    constructor(s: String) { label = "str:" + s }
}
private object ObjectFromInt : ObjectOverloadBase(7)
private object ObjectFromString : ObjectOverloadBase("hi")
private fun caseNamedObjectSuperCtorOverload() {
    println(ObjectFromInt.label)
    println(ObjectFromString.label)
}

private open class ObjectTopLevelBase(val s: Int)
private val objectCtorSeed = 40
private object ObjectTopLevelChild : ObjectTopLevelBase(objectCtorSeed + 2)
private fun caseNamedObjectTopLevelArg() = (ObjectTopLevelChild.s).toString()

private open class ObjectInitOrderBase(val step: Int)
private object ObjectInitOrderChild : ObjectInitOrderBase(3) {
    val own: Int = step * 10
}
private fun caseNamedObjectInitOrder() = (ObjectInitOrderChild.own).toString()

private open class ObjectOverrideBase { open fun describe(): String = "base" }
private object ObjectOverrideChild : ObjectOverrideBase() { override fun describe(): String = "named" }
private fun caseNamedObjectOverrideDispatch(): String {
    val b: ObjectOverrideBase = ObjectOverrideChild
    return b.describe()
}

private open class NestedCtorBase(val v: Int)
private class NestedCtorOuter { object N : NestedCtorBase(9) }
private fun caseNestedObjectSuperCtorArgs() {
    println(NestedCtorOuter.N.v)
    println(NestedCtorOuter.N is NestedCtorBase)
}

private open class NestedInterfaceCtorBase(val v: Int)
private interface NestedCtorTag { fun tag(): String }
private class NestedInterfaceCtorOuter {
    object M : NestedInterfaceCtorBase(5), NestedCtorTag { override fun tag(): String = "M" }
}
private fun caseNestedObjectIfaceSuperCtor() {
    println(NestedInterfaceCtorOuter.M.v)
    println(NestedInterfaceCtorOuter.M.tag())
    println(NestedInterfaceCtorOuter.M is NestedCtorTag)
}

private open class NestedAccessBase(val flag: Boolean, val num: Int)
private class NestedAccessHolder {
    object O : NestedAccessBase(true, 42)
    fun check() { println("${O.flag} ${O.num}") }
}
private class NestedAccessHolder2 {
    object O2 : NestedAccessBase(true, 43) { val own = "mine" }
    fun check2() { println("${O2.flag} ${O2.num} ${O2.own}") }
}
private object NestedAccessOuter {
    object O3 : NestedAccessBase(true, 44)
    fun check3() { println("${O3.flag} ${O3.num}") }
}
private fun caseNestedObjectFirstMemberAccess() {
    NestedAccessHolder().check()
    NestedAccessHolder2().check2()
    NestedAccessOuter.check3()
}

private enum class EnumEntriesIndexMinimalReproDirection { NORTH, SOUTH }
private fun caseEnumEntriesIndexMinimalRepro() = (enumEntries<EnumEntriesIndexMinimalReproDirection>()[0]).toString()

private enum class EnumEntriesIndexReceiverShapesDirection { NORTH, SOUTH, EAST, WEST }

private fun caseEnumEntriesIndexReceiverShapes() {
    println(EnumEntriesIndexReceiverShapesDirection.entries[1])
    println(EnumEntriesIndexReceiverShapesDirection.entries.get(2))
    val entries: EnumEntries<EnumEntriesIndexReceiverShapesDirection> = EnumEntriesIndexReceiverShapesDirection.entries
    for (i in entries.indices) {
        println(entries[i])
    }
    println(entries[0] == EnumEntriesIndexReceiverShapesDirection.NORTH)
    println(enumValues<EnumEntriesIndexReceiverShapesDirection>()[2] == EnumEntriesIndexReceiverShapesDirection.entries[2])
}

private enum class EnumAnyWideningMinimalReproDirection { NORTH, SOUTH }
private fun caseEnumAnyWideningMinimalRepro() {
    val x: Any = EnumAnyWideningMinimalReproDirection.NORTH
    println(x)
    println(listOf(EnumAnyWideningMinimalReproDirection.NORTH, EnumAnyWideningMinimalReproDirection.SOUTH))
}

private enum class EnumAnyWideningIsAsDirection { NORTH, SOUTH, EAST, WEST }

private fun caseEnumAnyWideningIsAs() {
    val boxed: Any = EnumAnyWideningIsAsDirection.WEST
    println(boxed is EnumAnyWideningIsAsDirection)
    val unboxed = boxed as EnumAnyWideningIsAsDirection
    println(unboxed)
    val safe = boxed as? EnumAnyWideningIsAsDirection
    if (safe != null) println(safe) else println("null")
    println(EnumAnyWideningIsAsDirection::class.isInstance(boxed))
    println(EnumAnyWideningIsAsDirection::class.isInstance("not an enum"))
    val wrong: Any = 42
    val wrongSafe = wrong as? EnumAnyWideningIsAsDirection
    if (wrongSafe != null) println(wrongSafe) else println("null")
}

private enum class EnumEntryBodyImplicitNameE {
    A {
        override fun describe(): String = "base-" + name
    };
    abstract fun describe(): String
}

private fun caseEnumEntryBodyImplicitName() = EnumEntryBodyImplicitNameE.A.describe()

private enum class EnumCollectionHOFConstructorPropertyColor(val rgb: Int) {
    RED(0xFF0000),
    GREEN(0x00FF00),
    BLUE(0x0000FF),
}

private fun caseEnumCollectionHOFConstructorProperty() {
    println(EnumCollectionHOFConstructorPropertyColor.entries.find { it.rgb == 0xFF0000 })
    println(EnumCollectionHOFConstructorPropertyColor.values().find { it.rgb == 0x00FF00 })
    println(EnumCollectionHOFConstructorPropertyColor.entries.find { it.rgb == 123456 })
}

private enum class EnumEntriesIndexedAccessDirection { NORTH, SOUTH, EAST, WEST }

private fun caseEnumEntriesIndexedAccess() {
    println(EnumEntriesIndexedAccessDirection.entries[0])
    println(EnumEntriesIndexedAccessDirection.entries[3])
    println(enumEntries<EnumEntriesIndexedAccessDirection>()[1])
    println(EnumEntriesIndexedAccessDirection.entries[0] == EnumEntriesIndexedAccessDirection.NORTH)
    println(EnumEntriesIndexedAccessDirection.entries[1] == EnumEntriesIndexedAccessDirection.SOUTH)
    println(EnumEntriesIndexedAccessDirection.entries[0] == EnumEntriesIndexedAccessDirection.SOUTH)
    println(enumValues<EnumEntriesIndexedAccessDirection>()[2] == EnumEntriesIndexedAccessDirection.EAST)
}

private enum class FullyQualifiedEnumValuesAndEntriesColor { RED, GREEN, BLUE }
private fun caseFullyQualifiedEnumValuesAndEntries() {
    println(kotlin.enumValues<FullyQualifiedEnumValuesAndEntriesColor>().size)
    println(kotlin.enums.enumEntries<FullyQualifiedEnumValuesAndEntriesColor>().size)
}

private enum class EnumValuesForInConstructorPropertyDogs(val id: String) {
    BULLDOG("bulldog"), TERRIER("terrier"), HOUND("hound"), MASTIFF("mastiff")
}

private fun caseEnumValuesForInConstructorProperty() {
    for (value in EnumValuesForInConstructorPropertyDogs.values())
        println("${value.name} -> ${value.id}")
}

private enum class Choice { FIRST, SECOND }
private fun number(x: Int?): Int = x ?: 42
private fun ordinal(x: Choice?): Int = (x ?: Choice.SECOND).ordinal
private fun encoding(x: Charset?): String = (x ?: Charsets.UTF_16).name()
private fun text(x: String?): String = x ?: "fallback"

private fun caseNativeNullableZero() {
    println(number(0))
    println(number(null))
    println(ordinal(Choice.FIRST))
    println(ordinal(null))
    println(encoding(Charsets.UTF_8))
    println(encoding(null))
    println(text(null))
}

fun main() {
    println("[top_level_initialization] ${caseTopLevelInitialization()}")
    println("[initialization_order] ${initializationEvents.joinToString(",")}")
    println("[superclass_initialization_order] ${caseSuperclassInitializationOrder()}")
    println("[top_level_if_initializers_runtime]")
    caseTopLevelIfInitializersRuntime()
    println("[top_level_string_property_read_runtime]")
    caseTopLevelStringPropertyReadRuntime()
    println("[named_object_super_ctor_args] ${caseNamedObjectSuperCtorArgs()}")
    println("[named_object_no_ctor_args]")
    caseNamedObjectNoCtorArgs()
    println("[named_object_super_ctor_overload]")
    caseNamedObjectSuperCtorOverload()
    println("[named_object_top_level_arg] ${caseNamedObjectTopLevelArg()}")
    println("[named_object_init_order] ${caseNamedObjectInitOrder()}")
    println("[named_object_override_dispatch] ${caseNamedObjectOverrideDispatch()}")
    println("[nested_object_super_ctor_args]")
    caseNestedObjectSuperCtorArgs()
    println("[nested_object_iface_super_ctor]")
    caseNestedObjectIfaceSuperCtor()
    println("[nested_object_first_member_access]")
    caseNestedObjectFirstMemberAccess()
    println("[enum_entries_index_minimal_repro] ${caseEnumEntriesIndexMinimalRepro()}")
    println("[enum_entries_index_receiver_shapes]")
    caseEnumEntriesIndexReceiverShapes()
    println("[enum_any_widening_minimal_repro]")
    caseEnumAnyWideningMinimalRepro()
    println("[enum_any_widening_is_as]")
    caseEnumAnyWideningIsAs()
    println("[enum_entry_body_implicit_name] ${caseEnumEntryBodyImplicitName()}")
    println("[enum_collection_hofconstructor_property]")
    caseEnumCollectionHOFConstructorProperty()
    println("[enum_entries_indexed_access]")
    caseEnumEntriesIndexedAccess()
    println("[fully_qualified_enum_values_and_entries]")
    caseFullyQualifiedEnumValuesAndEntries()
    println("[enum_values_for_in_constructor_property]")
    caseEnumValuesForInConstructorProperty()
    println("[native_nullable_zero]")
    caseNativeNullableZero()
}
