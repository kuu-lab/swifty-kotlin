// DIFF_EXPECT_STDERR_EMPTY
import ConstructorMark as constructor
import kotlin.properties.Delegates
import kotlin.reflect.KClass
import kotlin.reflect.KProperty
import kotlin.reflect.KFunction

// KUU-3404: constructor arguments must run before the class companion initializer.
val logger = StringBuilder()

inline fun <T> logged(message: String, result: () -> T): T {
    logger.append(message)
    return result()
}

class A(val first: String, val second: String) {
    init { logger.append("A.<init>;") }
    companion object { init { logger.append("A.<clinit>;") } }
}

val local = A(logged("args;") { "O" }, "K")

private var enumentrydefault1Counter = 0
private fun enumentrydefault1Next(): Int { enumentrydefault1Counter++; return enumentrydefault1Counter }
private enum class enumentrydefault1E(val id: Int) { A(enumentrydefault1Next()), B(enumentrydefault1Next()) }

private fun caseConstructorArgumentsAreEvaluatedOnce() {
    println(enumentrydefault1Counter)
    println(enumentrydefault1E.A.id)
    println(enumentrydefault1E.A.id)
    println(enumentrydefault1E.B.id)
    println(enumentrydefault1Counter)
}

private var enumentrydefault2Calls = 0
private fun enumentrydefault2NextValue(): Int { enumentrydefault2Calls++; return enumentrydefault2Calls }
private enum class enumentrydefault2E(val value: Int = enumentrydefault2NextValue()) { A(), B() }

private fun caseDefaultConstructorExpressionsAreEvaluatedOnce() {
    println(enumentrydefault2Calls)
    println(enumentrydefault2E.A.value)
    println(enumentrydefault2E.A.value)
    println(enumentrydefault2E.B.value)
    println(enumentrydefault2Calls)
}

private enum class enumentrydefault3E(var value: Int) { A(1) }

private fun casePrimaryConstructorVarWritesUseEntryStorage() {
    println(enumentrydefault3E.A.value)
    enumentrydefault3E.A.value = 7
    println(enumentrydefault3E.A.value)
}

private enum class enumentrydefault4E(val label: String, val code: Int) {
    PRIMARY("primary", 0),
    NAMED(code = 5, label = "named"),
    EMPTY(),
    NUMBER(7),
    DEFAULTED(marker = "named-default"),
    BOOLEAN(true);

    var trace = "primary"

    constructor() : this("empty", 1) { trace = "noarg" }
    constructor(value: Int) : this(value.toString(), value) { trace = "int" }
    constructor(flag: Boolean = false, marker: String = "default") :
        this(marker, if (flag) 2 else 3) {
        trace = if (flag) "boolean-true" else "boolean-default"
    }
}

private class SecondaryConstructorUnitReturnProbe {
    val prop: Int
    constructor(arg: Boolean) {
        if (arg) { prop = 1; return Unit }
        prop = 2
    }
}
private fun caseSecondaryConstructorUnitReturn() {
    println(SecondaryConstructorUnitReturnProbe(true).prop)
    println(SecondaryConstructorUnitReturnProbe(false).prop)
}

private fun caseSecondaryConstructorSelectionAndBodies() {
    println("${enumentrydefault4E.PRIMARY.label}:${enumentrydefault4E.PRIMARY.trace}")
    println("${enumentrydefault4E.NAMED.label}:${enumentrydefault4E.NAMED.trace}")
    println("${enumentrydefault4E.EMPTY.label}:${enumentrydefault4E.EMPTY.trace}")
    println("${enumentrydefault4E.NUMBER.label}:${enumentrydefault4E.NUMBER.trace}")
    println("${enumentrydefault4E.DEFAULTED.label}:${enumentrydefault4E.DEFAULTED.trace}")
    println("${enumentrydefault4E.BOOLEAN.label}:${enumentrydefault4E.BOOLEAN.trace}")
}

private enum class enumentrydefault5C(val r: Int, val g: Int, val b: Int = r + 1) { enumentrydefault5X(g = 1, r = 2), Y(5, 6) }

private fun caseNamedArgumentsAndDefaultsReferringToEarlierParameters() {
    println("${enumentrydefault5C.enumentrydefault5X.r} ${enumentrydefault5C.enumentrydefault5X.g} ${enumentrydefault5C.enumentrydefault5X.b}")
    println("${enumentrydefault5C.Y.r} ${enumentrydefault5C.Y.g} ${enumentrydefault5C.Y.b}")
}


private fun localDefaultFoo(): String {
    fun bar(x: String, y: String = x): String {
        return y
    }

    return bar("OK")
}

private fun localDefaultBox(): String {
    return localDefaultFoo()
}

private fun localDefaultTopLevel(x: String, y: String = x): String = y

private class LocalDefaultHolder {
    fun member(x: String, y: String = x): String = y
}

private fun caseLocalFunctionEarlierArgumentDefault() {
    println(localDefaultBox())

    fun literal(value: String, suffix: String = "!"): String = value + suffix
    println(literal("literal"))
    println(literal("ignored", "explicit"))

    println(localDefaultTopLevel("top"))
    println(LocalDefaultHolder().member("member"))
}


private class LocalDefaultCharTest<T: Char>(val k: T) {
    fun test(): String {
        fun nested(x: T = k): String = "O$x"
        return nested()
    }
}

private fun caseLocalFunctionGenericReceiverDefault() {
    println(LocalDefaultCharTest('K').test())
}

private enum class enumentrydefault6E { A, B; init { println("init " + name) } }

private fun caseInitBlocksRunOnFirstAccess() {
    println("start")
    println(enumentrydefault6E.A)
    println(enumentrydefault6E.values().size)
}

private enum class enumentrydefault7E(val n: Int) {
    A(3), B(4);
    val sq = n * n
    var hits = 0
    val tag: String
    init { tag = name + sq }
    fun bump() { hits += 10 }
}

private fun caseBodyPropertiesAreStoredPerEntry() {
    enumentrydefault7E.A.hits++
    enumentrydefault7E.A.bump()
    enumentrydefault7E.B.hits = 5
    println(enumentrydefault7E.A.sq)
    println(enumentrydefault7E.B.sq)
    println(enumentrydefault7E.A.hits)
    println(enumentrydefault7E.B.hits)
    println(enumentrydefault7E.B.tag)
}

private enum class enumentrydefault8Op {
    PLUS { override val sym = "+" },
    MINUS { override val sym = "-" };
    abstract val sym: String
}

private fun caseEntryBodyOverrideVal() {
    println(enumentrydefault8Op.PLUS.sym + enumentrydefault8Op.MINUS.sym)
    for (op in enumentrydefault8Op.entries) println(op.sym)
}

private enum class enumentrydefault9Direction() {
    NORTH {
        val someSpecialValue = "OK"
        override fun f() = someSpecialValue
    },
    SOUTH { override fun f() = "LITERAL" };
    val bodyValue = "CLASS"
    fun readBodyValue() = bodyValue
    abstract fun f(): String
}

private enum class enumentrydefault9X {
    B {
        val value2 = "OK"
        override val value = { value2 }
    };
    abstract val value: () -> String
}

private fun caseEntryBodyStoredPropertiesAreReadableFromOverrides() {
    println(enumentrydefault9Direction.NORTH.f())
    println(enumentrydefault9Direction.SOUTH.f())
    println(enumentrydefault9Direction.NORTH.readBodyValue())
    println(enumentrydefault9X.B.value())
}

private interface enumentrydefault10HasCode { val code: Int }
private enum class enumentrydefault10St(override val code: Int) : enumentrydefault10HasCode { OK(200), NF(404) }

private fun caseInterfacePropertyOverriddenByConstructorPropertyThroughInterface() {
    val h: enumentrydefault10HasCode = enumentrydefault10St.NF
    println(h.code)
    println(enumentrydefault10St.OK.code)
}

private fun caseCompanionConstructorArgumentInitializationOrder() {
    println(logger.toString())
}

enum class MigrationEnumCompanionD { A, B; companion object { fun f(): Int = 1 } }
// KUU-2037: abstract Enum receivers must read tagged enum boxes, not stored fields.
fun <T : Enum<T>> enumName(value: T): String = value.name
fun <T : Enum<T>> enumOrdinal(value: T): Int = value.ordinal
fun <T : Enum<T>> names(values: Array<T>): String = values.joinToString { it.name }
fun <T : Enum<T>> ordinals(values: Array<T>): String = values.joinToString { it.ordinal.toString() }
fun <T : Enum<T>> T.implicitName(): String = name
fun <T : Enum<T>> T.implicitOrdinal(): Int = ordinal
fun <T : Enum<T>> T.same(other: T): Boolean = this == other
fun <T : Enum<T>> safeName(value: T?): String? = value?.name
fun <T : Enum<T>> safeOrdinal(value: T?): Int? = value?.ordinal
fun baseName(value: Enum<*>): String = value.name
fun baseOrdinal(value: Enum<*>): Int = value.ordinal
fun Enum<*>.baseImplicitName(): String = name
fun Enum<*>.baseImplicitOrdinal(): Int = ordinal
inline fun <T : Enum<T>> inlineName(value: T): String = value.name
inline fun inlineBaseName(value: Enum<*>): String = value.name
inline fun <T : Enum<T>> T.inlineImplicitName(): String = name
class Named(val name: String, val ordinal: Int)
enum class E { A, B }
enum class Other { A, C; override fun toString(): String = "override" }
private fun caseGenericEnumBaseProperties() {
    println(enumName(E.A))
    println(enumName(E.B))
    println(enumOrdinal(E.A))
    println(enumOrdinal(E.B))
    println(names(E.values()))
    println(ordinals(E.values()))
    println(E.B.implicitName())
    println(E.B.implicitOrdinal())
    println(safeName(E.B))
    println(safeName<E>(null))
    println(safeOrdinal(E.A))
    println(safeOrdinal<E>(null))
    println(baseName(Other.C))
    println(baseOrdinal(Other.C))
    println(enumName(Other.C))
    println(Other.C.toString())
    val boxed: Any = E.B
    println(enumName(boxed as E))
    println(E.B.name)
    println(E.B.ordinal)
    val named = Named("field", 7)
    println(named.name)
    println(named.ordinal)
    println(inlineName(E.A))
    println(inlineBaseName(E.B))
    println(E.B.inlineImplicitName())
    val otherBoxed: Any = Other.C
    println(otherBoxed)
    println(names(Other.values()))
    println(E.A.baseImplicitName())
    println(Other.C.baseImplicitOrdinal())
    println((boxed as E).same(E.B))
    println((otherBoxed as Other).same(Other.C))
    println(E.B.same(E.B))
}

private fun case_enum_companion_class_name() {
    println(MigrationEnumCompanionD.f())
}

enum class MigrationEnumDirection {
    NORTH, SOUTH, EAST, WEST;

    companion object {
        val label: String = "compass"
        fun count(): Int = 4
        fun opposite(direction: MigrationEnumDirection): MigrationEnumDirection = when (direction) {
            MigrationEnumDirection.NORTH -> MigrationEnumDirection.SOUTH
            MigrationEnumDirection.SOUTH -> MigrationEnumDirection.NORTH
            MigrationEnumDirection.EAST -> MigrationEnumDirection.WEST
            MigrationEnumDirection.WEST -> MigrationEnumDirection.EAST
        }
    }
}

class MigrationEnumPlain { companion object { fun g(): Int = 2 } }

private fun case_enum_companion_and_synthetic_members() {
    println(MigrationEnumPlain.g())
    println(MigrationEnumDirection.count())
    println(MigrationEnumDirection.label)
    println(MigrationEnumDirection.opposite(MigrationEnumDirection.NORTH))
    println(MigrationEnumDirection.NORTH)
    println(MigrationEnumDirection.values().size)
    println(MigrationEnumDirection.valueOf("SOUTH"))
    println(MigrationEnumDirection.entries)
}

interface MigrationEnumShape {
    val side: Int
    fun area(scale: Int): Int
    fun label(): String = "shape"
}
enum class MigrationEnumSquare(override val side: Int) : MigrationEnumShape {
    SMALL(2), BIG(5);
    override fun area(scale: Int): Int = side * side * scale
}
fun migrationEnumShapeTotal(vararg shapes: MigrationEnumShape): Int = shapes.sumOf { it.area(1) }

private enum class DiffEnumPropertyColor { RED, GREEN, BLUE }

private fun case_concrete_enum_name_and_ordinal() {
    println(DiffEnumPropertyColor.RED.name)
    println(DiffEnumPropertyColor.RED.ordinal)
    println(DiffEnumPropertyColor.GREEN.name)
    println(DiffEnumPropertyColor.GREEN.ordinal)
}

private interface DiffBuiltinEnumOrdinal { val ordinal: Int }
private enum class DiffBuiltinEnumOrdinalEntry : DiffBuiltinEnumOrdinal { X }
private fun case_builtin_enum_ordinal_through_interface() { println((DiffBuiltinEnumOrdinalEntry.X as DiffBuiltinEnumOrdinal).ordinal) }

private fun case_enum_interface_dispatch_collections_vararg() {
    val shapes: List<MigrationEnumShape> = listOf(MigrationEnumSquare.SMALL, MigrationEnumSquare.BIG)
    println(shapes.map { it.area(2) })
    println(shapes.map { it.label() })
    val array: Array<MigrationEnumShape> = arrayOf(MigrationEnumSquare.BIG)
    println(array.map { it.side })
    println(migrationEnumShapeTotal(MigrationEnumSquare.SMALL, MigrationEnumSquare.BIG))
    val direct: MigrationEnumShape = MigrationEnumSquare.BIG
    println(direct.area(1))
}

// BUG-225: retain concrete enum/interface type checks and direct/nullable casts.
interface Labeled

enum class Medal : Labeled { BRONZE, SILVER, GOLD }

fun classifyMedal(medal: Medal): String =
    if (medal is Medal) "enum-yes" else "enum-no"

fun classifyLabel(medal: Medal): String =
    if (medal is Labeled) "label-yes" else "label-no"

private fun caseBug225StaticallyTypedEnumChecks() {
    println(Medal.BRONZE is Medal)
    println(Medal.BRONZE is Labeled)

    val medal: Medal = Medal.SILVER
    println(medal is Medal)
    println(medal is Labeled)

    println(classifyMedal(Medal.GOLD))
    println(classifyLabel(Medal.GOLD))

    println(Medal.BRONZE as Medal)
    println(Medal.SILVER as? Medal)
    println(Medal.GOLD as Labeled)
    println(Medal.BRONZE as? Labeled)
}

// KUU-3812: `KFunctionN.returnType` on a callable reference to a *generic*
// function needs an ABI-only adapter (erased parameter inputs), but the
// value still exposes KCallable reflection metadata. Previously the adapter
// hid KCallable identity, so `.returnType` fell back to an itable dispatch
// and crashed with KSWIFTK-RUNTIME-0001. The return type renders the literal
// type variable (`T`, `kotlin.Pair<T, U>`), matching JVM kotlin-reflect.
fun <T> foo(x: T) = x
fun <T, U> pair(a: T, b: U): Pair<T, U> = Pair(a, b)
fun plain(x: Int) = x + 1

private enum class EnumVararg1E(vararg val items: Int) { A(1, 2) }

private fun caseVarargPropertyUsesStableEntryStorage() {
    val items = EnumVararg1E.A.items
    println(items === EnumVararg1E.A.items)
    items[0] = 7
    println(EnumVararg1E.A.items[0])
}

private enum class EnumVararg2E(p0: Int = 0, p1: Int = 1, p2: Int = 2, p3: Int = 3, p4: Int = 4, p5: Int = 5, p6: Int = 6, p7: Int = 7, p8: Int = 8, p9: Int = 9, p10: Int = 10, p11: Int = 11, p12: Int = 12, p13: Int = 13, p14: Int = 14, p15: Int = 15, p16: Int = 16, p17: Int = 17, p18: Int = 18, p19: Int = 19, p20: Int = 20, p21: Int = 21, p22: Int = 22, p23: Int = 23, p24: Int = 24, p25: Int = 25, p26: Int = 26, p27: Int = 27, p28: Int = 28, p29: Int = 29, p30: Int = 30, p31: Int = 31, p32: Int = 32, p33: Int = 33, p34: Int = 34, p35: Int = 35, p36: Int = 36, p37: Int = 37, p38: Int = 38, p39: Int = 39, p40: Int = 40, p41: Int = 41, p42: Int = 42, p43: Int = 43, p44: Int = 44, p45: Int = 45, p46: Int = 46, p47: Int = 47, p48: Int = 48, p49: Int = 49, p50: Int = 50, p51: Int = 51, p52: Int = 52, p53: Int = 53, p54: Int = 54, p55: Int = 55, p56: Int = 56, p57: Int = 57, p58: Int = 58, p59: Int = 59, p60: Int = 60, p61: Int = 61, p62: Int = 62, vararg val items: Int, val last: Int = 99) {
    A(items = intArrayOf(1, 2))
}
private fun caseDefaultsBeyondTheCallABIMaskRemainEvaluated() { println(EnumVararg2E.A.last); println(EnumVararg2E.A.items.joinToString()) }

private var EnumVararg3Counter = 0
private fun EnumVararg3Next(): Int { EnumVararg3Counter++; return EnumVararg3Counter }
private enum class EnumVararg3E(val p0: Int = 0, val p1: Int = EnumVararg3Next(), val p2: Int = 2, val p3: Int = 3, val p4: Int = 4, val p5: Int = 5, val p6: Int = 6, val p7: Int = 7, val p8: Int = 8, val p9: Int = 9, val p10: Int = 10, val p11: Int = 11, val p12: Int = 12, val p13: Int = 13, val p14: Int = 14, val p15: Int = 15, val p16: Int = 16, val p17: Int = 17, val p18: Int = 18, val p19: Int = 19, val p20: Int = 20, val p21: Int = 21, val p22: Int = 22, val p23: Int = 23, val p24: Int = 24, val p25: Int = 25, val p26: Int = 26, val p27: Int = 27, val p28: Int = 28, val p29: Int = 29, val p30: Int = 30, val p31: Int = 31, val p32: Int = 32, val p33: Int = 33, val p34: Int = 34, val p35: Int = 35, val p36: Int = 36, val p37: Int = 37, val p38: Int = 38, val p39: Int = 39, val p40: Int = 40, val p41: Int = 41, val p42: Int = 42, val p43: Int = 43, val p44: Int = 44, val p45: Int = 45, val p46: Int = 46, val p47: Int = 47, val p48: Int = 48, val p49: Int = 49, val p50: Int = 50, val p51: Int = 51, val p52: Int = 52, val p53: Int = 53, val p54: Int = 54, val p55: Int = 55, val p56: Int = 56, val p57: Int = 57, val p58: Int = 58, val p59: Int = 59, val p60: Int = 60, val p61: Int = 61, val p62: Int = 62, vararg val items: Int, val linked: Int = p1 + p62) {
    A(p62 = EnumVararg3Next(), p0 = EnumVararg3Next())
}
private fun caseParameterPlanSupportsWideNamedDefaultsAndEarlierReferences() {
    println("${EnumVararg3E.A.p0}:${EnumVararg3E.A.p1}:${EnumVararg3E.A.p62}:${EnumVararg3E.A.items.size}:${EnumVararg3E.A.linked}")
    println(EnumVararg3Counter)
}

private enum class EnumVararg4E {
    A;
    constructor() {}
    init { println("init") }
}
private fun caseSecondaryConstructorOnlyEnumRetainsBodyInitialization() { println(EnumVararg4E.A) }

private fun caseGenericKFunctionReturnType() {
    val bar: kotlin.reflect.KFunction1<Int, Int> = ::foo
    println(bar.returnType.toString())
    println(bar.parameters[0].type.toString())

    // A different instantiation of the same generic reference still renders
    // the declared type variable, not the written type argument.
    val asString: kotlin.reflect.KFunction1<String, String> = ::foo
    println(asString.returnType.toString())

    // Multi-parameter generic functions render nested type variables.
    val p: kotlin.reflect.KFunction2<Int, String, Pair<Int, String>> = ::pair
    println(p.returnType.toString())

    // Non-generic references keep qualified concrete rendering.
    val q: kotlin.reflect.KFunction1<Int, Int> = ::plain
    println(q.returnType.toString())
    println(bar.toString())
}

private interface TextSource {
    val text: String
    fun render(): String = "[$text]"
}

private class PlainText(override val text: String) : TextSource

private class PrefixedText(
    private val prefix: String,
    private val delegate: TextSource,
) : TextSource by delegate {
    override val text: String
        get() = "$prefix:${delegate.text}"
}

interface ExtensionPropertyContract {
    val Int.a: String
    fun Int.foo(): String
}

class ExtensionPropertyImplementation : ExtensionPropertyContract {
    override val Int.a: String get() = "interface property"
    override fun Int.foo(): String = "interface function"
    val ordinary: String = "member property"
}

val Int.packageProperty: String get() = "package extension property"

class LocalExtensionProperty {
    val Int.local: String get() = "class member extension property"
    fun read(): String = 1.local
}

fun caseInterfaceMemberExtensionProperty(): String = with(ExtensionPropertyImplementation()) {
    if (1.foo() == "interface function"
        && 1.a == "interface property"
        && 1.packageProperty == "package extension property"
        && ordinary == "member property"
        && LocalExtensionProperty().read() == "class member extension property"
    ) {
        "OK"
    } else {
        "FAIL"
    }
}

open class PBase(protected val off: Int)

class PDerived : PBase(10) {
    val Int.score: Int
        get() = this + off
    fun use() { println(2.score) }
}

class Scores(private val off: Int) {
    private var stored: Int = 0
    val Int.score: Int
        get() = this + this@Scores.off
    val Int.relay: Int
        get() = score
    var Int.total: Int
        get() = this + stored + off
        set(value) { stored = value - this - off }
    val String.label: String
        get() = this + off
    fun use() {
        println(2.score)
        3.total = 20
        println(3.total)
        3.total += 4
        println(3.total)
        println(stored)
        println("score=".label)
        val n: Int? = 2
        println(n?.score)
        val block = { 3.score }
        println(block())
        println(4.relay)
    }
}

open class VirtualBase {
    protected var stored: Int = 0
    open val Int.score: Int get() = this + 10
    open var Int.total: Int
        get() = this + stored
        set(value) { stored = value - this }
    fun use() {
        println(2.score)
        2.total = 42
        println(2.total)
        2.total += 4
        println(2.total)
        println(stored)
    }
}

class VirtualDerived : VirtualBase() {
    override val Int.score: Int get() = this + 20
    override var Int.total: Int
        get() = this + stored + 20
        set(value) { stored = value - this - 20 }
}

open class VirtualProperty4Base {
    open var p: Int = 1
}
class VirtualProperty4Derived : VirtualProperty4Base() {
    override var p: Int = 2
}
private fun caseBug223IntPropertyBoxing() {
    val b: VirtualProperty4Base = VirtualProperty4Derived()
    println(b.p)
    b.p = 99
    println(b.p)
}

abstract class VirtualProperty6Shape {
    abstract val area: Double
    fun doubledArea(): Double = area * 2.0
}
class VirtualProperty6Square(private val side: Double) : VirtualProperty6Shape() {
    override val area: Double get() = side * side
}
private fun caseBug223AbstractPropertyInsideBaseMethod() {
    val shape: VirtualProperty6Shape = VirtualProperty6Square(3.0)
    println(shape.doubledArea())
}

open class VirtualProperty7Base {
    open val p = "bp"
}
class VirtualProperty7Derived : VirtualProperty7Base() {
    override val p = "dp"
}
private fun caseBug223DirectReceiverRead() {
    val d = VirtualProperty7Derived()
    println(d.p)
}

// BUG-227: an open/abstract/override *class* property (stored, custom-getter,
// or custom-setter) read or written through a base-typed reference must
// dispatch to the actual runtime type's accessor, exactly like an ordinary
// open/override method already does. Before the fix, every access resolved
// the accessor purely from the receiver's static type, so a base-typed
// reference always observed the base declaration's own storage — basic
// class inheritance polymorphism was broken for properties.
open class VirtualProperty8Base {
    open val p = "bp"
    open fun f() = "base"
}

class VirtualProperty8Derived : VirtualProperty8Base() {
    override val p = "dp"
    override fun f() = "derived"
}

open class VirtualProperty8GetterBase {
    open val p: String get() = "bp"
}

class VirtualProperty8GetterDerived : VirtualProperty8GetterBase() {
    override val p: String get() = "dp"
}

open class VirtualProperty8SetterBase {
    open var p: String = "base-init"
        set(value) { field = "base:" + value }
}

class VirtualProperty8SetterDerived : VirtualProperty8SetterBase() {
    override var p: String = "derived-init"
        set(value) { field = "derived:" + value }
}

abstract class VirtualProperty8Shape {
    abstract val area: Double
}

class VirtualProperty8Square(val side: Double) : VirtualProperty8Shape() {
    override val area: Double get() = side * side
}

private fun caseBug223ClassPropertyVirtualDispatch() {
    val b: VirtualProperty8Base = VirtualProperty8Derived()
    println(b.p)
    println(b.f())

    val g: VirtualProperty8GetterBase = VirtualProperty8GetterDerived()
    println(g.p)

    val s: VirtualProperty8SetterBase = VirtualProperty8SetterDerived()
    s.p = "x"
    println(s.p)

    val shape: VirtualProperty8Shape = VirtualProperty8Square(3.0)
    println(shape.area)
}

fun caseMemberExtensionPropertyReceivers() {
    PDerived().use()
    Scores(7).use()
    Scores(11).use()
    VirtualDerived().use()
}

fun caseClassDelegation(): String {
    val source: TextSource = PrefixedText("outer", PlainText("inner"))
    return "${source.text}|${source.render()}"
}

private fun makeLocalDataClassCaptured(seed: Int): Any {
    data class Captured(val i: Int) {
        val extra = seed
        fun captured(): Int = seed
    }
    val value = Captured(3)
    println(value.captured())
    println(value.copy().captured())
    return value
}

private data class CopyDefaultCarriers(
    val wide: Long, val single: Float, val real: Double, val flag: Boolean,
    val label: String?, val narrow: Int
)

private fun caseLocalDataClassCapturedMethods() {
    val carriers = CopyDefaultCarriers(4294967297L, 1.25f, -2.5, true, "copy", 7)
    println(carriers.copy(narrow = 11))
    println(carriers.copy(label = null, flag = false))
    println(carriers.copy(wide = -9L, single = -0.5f, real = 3.0))
    println(carriers.copy())
    data class Local(val i: Int)
    println(Local(1) == Local(1))
    println(Local(1).toString())
    println(Local(1) == Local(2))
    println(Local(1).equals(null))
    println(Local(1).equals("other"))
    println(Local(1).hashCode())
    val erased: Any = Local(1)
    println(erased == Local(1))
    println(erased.toString())
    println(erased.hashCode())
    println(Local(1).copy())
    println(Local(1).copy(i = 2))
    val (i) = Local(4)
    println(i)
    val first = makeLocalDataClassCaptured(10)
    val second = makeLocalDataClassCaptured(20)
    println(first == second)
    println(first)
    println(first.hashCode())
    data class Custom(val i: Int) {
        override fun equals(other: Any?): Boolean = false
        override fun hashCode(): Int = 77
        override fun toString(): String = "custom"
    }
    println(Custom(1) == Custom(1))
    val custom: Any = Custom(1)
    println(custom.hashCode())
    println(custom.toString())
}

private class PrivateSetterReferenceHost {
    var value: String = "fail"
        private set

    fun bar(): String {
        class D { fun foo() = this@PrivateSetterReferenceHost::value }
        val r = D().foo()
        r.set("OK")
        return r.get()
    }
}
private fun caseLocalClassPrivateSetterReference() { println(PrivateSetterReferenceHost().bar()) }

fun caseLocalClassCapture(): String {
    var value = 4
    class Capture {
        fun read(): Int = value
    }

    val capture = Capture()
    value += 3
    return capture.read().toString()
}

class CopySet : HashSet<Int>(listOf(1, 2))
class ParameterCopy(elements: Collection<Int>) : HashSet<Int>(elements) {
    val initialSize = size
}
class SecondaryCopy : HashSet<Int> {
    constructor(elements: Collection<Int>) : super(elements)
    constructor() : this(listOf(4, 4, 5))
}
class CapacitySet(capacity: Int) : HashSet<Int>(capacity)
class FactorSet(capacity: Int, factor: Float) :
    HashSet<Int>(capacity, factor)

private fun caseHashSetSuperclassConstructors() {
    val values = CopySet()
    println(values.size)
    println(values.contains(1))
    println(values.contains(2))

    val source = mutableListOf(1, 2, 2)
    val copy = ParameterCopy(source)
    println(copy.initialSize)
    source.add(3)
    println(copy.contains(3))
    copy.add(4)
    println(source.contains(4))
    println(copy.size)
    println(ParameterCopy(emptyList()).size)
    println(SecondaryCopy().size)
    println(SecondaryCopy(listOf(8, 8)).contains(8))

    val capacity = CapacitySet(0)
    println(capacity.size)
    capacity.add(7)
    println(capacity.contains(7))
    println(CapacitySet(16).size)
    println(FactorSet(0, 0.75f).size)
    println(FactorSet(16, Float.POSITIVE_INFINITY).size)
    try { CapacitySet(-1); println("accepted negative capacity") }
    catch (e: IllegalArgumentException) { println("rejected negative capacity") }
    try { FactorSet(-1, 0.75f); println("accepted negative factor capacity") }
    catch (e: IllegalArgumentException) { println("rejected negative factor capacity") }
    try { FactorSet(1, 0f); println("accepted zero factor") }
    catch (e: IllegalArgumentException) { println("rejected zero factor") }
    try { FactorSet(1, -1f); println("accepted negative factor") }
    catch (e: IllegalArgumentException) { println("rejected negative factor") }
    try { FactorSet(1, Float.NaN); println("accepted NaN factor") }
    catch (e: IllegalArgumentException) { println("rejected NaN factor") }

    println(HashSet(listOf(1, 2, 2)).size)
    println(HashSet<Int>(8, 0.75f).size)
    println(LinkedHashSet(listOf(1, 2, 2)).size)
}

// KUU-2272: local subclasses must initialize captures inherited from a local base.
fun inheritedCaptureFoo(s: String): String {
    open class Local {
        fun f() = s
    }
    open class Derived : Local() {
        fun g() = f()
    }
    return Derived().g()
}

fun inheritedCaptureBox(): String = inheritedCaptureFoo("OK")

fun minimalLocalHierarchy(): String {
    val s = "OK"
    open class Local {
        fun f() = s
    }
    class Derived : Local()
    return Derived().f()
}

fun localCaptureWithoutInheritance(): String {
    val s = "OK"
    class Local {
        fun f() = s
    }
    return Local().f()
}

fun inheritedCaptureAcrossSeveralLevels(): String {
    val first = "O"
    val second = "K"
    open class Base {
        fun firstPart() = first
    }
    open class Middle : Base()
    class Derived : Middle() {
        fun secondPart() = second
    }
    val instance = Derived()
    return instance.firstPart() + instance.secondPart()
}

fun inheritedCaptureSurvivesShadowing(): String {
    val value = "base"
    open class Base {
        fun capturedValue() = value
    }
    class Derived(val value: String) : Base()
    val instance = Derived("derived")
    return instance.capturedValue() + "|" + instance.value
}

open class TopLevelBase(val value: String) {
    fun textValue() = value
}

fun localSubclassOfTopLevelBase(): String {
    val value = "OK"
    class Derived : TopLevelBase(value)
    return Derived().textValue()
}

private fun caseLocalInheritedCaptureMatrix() {
    println(inheritedCaptureBox())
    println(minimalLocalHierarchy())
    println(localCaptureWithoutInheritance())
    println(inheritedCaptureAcrossSeveralLevels())
    println(inheritedCaptureSurvivesShadowing())
    println(localSubclassOfTopLevelBase())
}

fun caseLocalSubclassInheritedCapture(): String {
    val text = "captured"
    open class LocalBase {
        fun read(): String = text
    }
    class LocalDerived : LocalBase()
    return LocalDerived().read()
}

// KUU-2960: local functions and local classes must share mutable capture cells.
fun recaptureVarCapturedInLocalClass1(): String {
    var x = ""
    class CapturesX {
        override fun toString() = x
    }
    fun localFun() = CapturesX()
    x = "OK"
    return localFun().toString()
}

fun recaptureVarCapturedInLocalClass2(): String {
    var x = ""
    class CapturesX {
        override fun toString() = x
    }
    fun outerFun1(): CapturesX {
        fun localFun() = CapturesX()
        return localFun()
    }
    x = "OK"
    return outerFun1().toString()
}

fun recaptureVarCapturedInLocalClass3(): String {
    var x = ""
    class CapturesX {
        override fun toString() = x
    }
    class LocalClass {
        fun foo() = CapturesX()
    }
    x = "OK"
    return LocalClass().foo().toString()
}

private fun caseKuu2960SharedCaptureCells() {
    println(recaptureVarCapturedInLocalClass1())
    println(recaptureVarCapturedInLocalClass2())
    println(recaptureVarCapturedInLocalClass3())
}

// KUU-2960: an object extending an inner class uses the `with` receiver as its outer.
class Kt10835X(val x: String) {
    open inner class Y {
        fun foo() = x
    }

    fun foo(s: String): String {
        with(Kt10835X(s + x)) {
            val obj = object : Y() {}
            return obj.foo()
        }
    }
}

private fun caseKuu2960InlineInnerOuter() {
    println(Kt10835X("K").foo("O"))
}

// KUU-2960: the generic receiver lambda must preserve its receiver as the inner outer.
fun <T, R> with2(receiver: T, block: T.() -> R): R = receiver.block()

class Kt10835aX(val x: String) {
    open inner class Y {
        fun foo() = x
    }

    fun foo(s: String): String {
        var result = ""
        with2(Kt10835aX(s + x)) {
            val obj = object : Y() {}
            result = obj.foo()
        }
        return result
    }
}

private fun caseKuu2960GenericInnerOuter() {
    println(Kt10835aX("K").foo("O"))
}

// Preserves source regression kuu_2914_virtual_call_during_super_init.kt.
// KUU-2914: virtual calls from a superclass initializer must dispatch to
// anonymous-object and local-class overrides that capture an enclosing mutable local.
abstract class WaitFor {
    init { condition() }
    abstract fun condition(): Boolean
}

fun case_codegen_kuu_2914_virtual_call_during_super_init() {
    var result = "fail"
    val anonymous = object : WaitFor() {
        override fun condition(): Boolean { result = "anonymous"; return true }
    }
    println(result)

    result = "fail"
    class LocalWaitFor : WaitFor() {
        override fun condition(): Boolean { result = "local"; return true }
    }
    val local = LocalWaitFor()
    println(result)
}

// Preserves source regression object_literal_member_nested_interface_delegation.kt.
// KUU-1936: an initializer's interface delegation must not become property delegation.
interface Iface { fun f(): Int }
class CodegenObjectLiteralMemberNestedInterfaceDelegationImpl : Iface { override fun f() = 1 }

fun case_codegen_object_literal_member_nested_interface_delegation(): Int {
    val o = object {
        val inner = object : Iface by CodegenObjectLiteralMemberNestedInterfaceDelegationImpl() { }
        fun g() = inner.f()
    }
    return o.g()
}

// Preserves source regression kt11634_4.kt.
interface CodegenKt116344A { fun foo(): String }

open class CodegenKt116344Base(val p: String) {
    open val a = object : CodegenKt116344A { override fun foo() = p }
}

open class Derived1(p: String) : CodegenKt116344Base(p) {
    override open val a = object : CodegenKt116344A { override fun foo() = "fail" }

    inner class Derived2(p: String) : CodegenKt116344Base(p) {
        val x = object : CodegenKt116344A by super<CodegenKt116344Base>@Derived1.a {}
    }
}

fun case_codegen_kt11634_4(): String {
    val outer = Derived1("OK")
    return outer.Derived2("inner").x.foo()
}

fun interface SAMObjectDelegateFunction { fun f(): String }
object SAMObjectDelegateContainer : SAMObjectDelegateFunction by { "OK" } {
    val marker: Int = 1
}
private fun case_migrated_sam_lambda_object_delegation() {
    println(SAMObjectDelegateContainer.f())
    println(SAMObjectDelegateContainer.marker)
}

interface ObjectDelegateInitService { fun value(): String }
object ObjectDelegateInitImpl : ObjectDelegateInitService { override fun value(): String = "delegate" }
fun makeObjectDelegateInitService(): ObjectDelegateInitService = ObjectDelegateInitImpl

class ObjectDelegateInitPropertyDelegate {
    operator fun getValue(thisRef: Any?, property: Any?): String = "property delegate"
}

val objectDelegateInitActual by ObjectDelegateInitPropertyDelegate()
val objectDelegateInitDirect = object : ObjectDelegateInitService by ObjectDelegateInitImpl {}
val objectDelegateInitChosen = object : ObjectDelegateInitService by when (true) { else -> ObjectDelegateInitImpl } {}
val objectDelegateInitCalled = object : ObjectDelegateInitService by makeObjectDelegateInitService() {}
val objectDelegateInitOrdinary = object : ObjectDelegateInitService { override fun value(): String = "ordinary" }
class ObjectDelegateInitHolder { val member = object : ObjectDelegateInitService by ObjectDelegateInitImpl {} }

interface GenericBound<A> {
    fun <T : A> echo(value: T): T
}
open class GenericBase<B> {
    open fun <T : B> echo(value: T): T {
        println("base:generic")
        return value
    }
}
class InheritedBound : GenericBase<Number>(), GenericBound<Number>
class InheritedBoundDelegate(base: GenericBound<Number>) : GenericBound<Number> by base
private fun caseInheritedBoundDelegationDispatch() {
    val delegate = InheritedBoundDelegate(InheritedBound())
    val control: GenericBound<Number> = delegate
    println(delegate.echo(7))
    println(control.echo(9))
}

private fun case_migrated_object_interface_delegation_property_initializers() {
    println(objectDelegateInitDirect.value())
    println(objectDelegateInitChosen.value())
    println(objectDelegateInitCalled.value())
    println(ObjectDelegateInitHolder().member.value())
    println(objectDelegateInitActual)
    println(objectDelegateInitOrdinary.value())
}

open class ObjectOverrideProbeBase { open fun describe(): String = "base" }
fun makeObjectOverrideProbe(): ObjectOverrideProbeBase = object : ObjectOverrideProbeBase() { override fun describe(): String = "anon" }
private fun caseMigratedObjectLiteralOverrideDispatchesThroughBaseTypedStaticType() { println(makeObjectOverrideProbe().describe()) }

open class ObjectCtorProbeVehicle(val name: String) {
    open fun describe(): String = "Vehicle($name)"
}
fun makeObjectCtorProbeVehicle(name: String): ObjectCtorProbeVehicle = object : ObjectCtorProbeVehicle(name) {
    override fun describe(): String = "Custom($name)"
}
private fun caseMigratedObjectLiteralRunsSuperclassConstructorWithArguments() {
    val vehicle = makeObjectCtorProbeVehicle("car")
    println(vehicle.name)
    println(vehicle.describe())
}

open class ObjectGenericCtorProbeBox<V>(val value: V) {
    open fun render(): String = "Box($value)"
}
fun <T> makeObjectGenericCtorProbeBox(value: T, onRender: (T) -> String): ObjectGenericCtorProbeBox<T> = object : ObjectGenericCtorProbeBox<T>(value) {
    override fun render(): String = onRender(value)
}
private fun caseMigratedObjectLiteralSuperclassConstructorArgumentResolvesGenericOuterParameter() {
    val box = makeObjectGenericCtorProbeBox(42) { v -> "Rendered($v)" }
    println(box.value)
    println(box.render())
}

// Preserves source regression anonymous_object_interface_delegation_members.kt.
// KUU-1588: inherited members, overrides, storage, and enclosing-scope delegates.
interface Parent<T> {
    fun read(): T
    fun readDefault(): T = read()
    fun echo(value: T): T
    var value: T
}
interface Child<T> : Parent<T>
class CodegenAnonymousObjectInterfaceDelegationMembersImpl : Child<Int> {
    override fun read(): Int = value
    fun echo(value: String): String = "wrong overload"
    override fun echo(value: Int): Int = value
    override var value: Int = 7
}

interface Left { fun left(): Int }
interface Right { fun right(): Int }
class LeftImpl(val n: Int) : Left { override fun left(): Int = n }
class RightImpl : Right { override fun right(): Int = 20 }
open class CodegenAnonymousObjectInterfaceDelegationMembersBase(val base: Int)
interface Overloaded { fun call(value: Int): Int; fun call(value: String): String }
class OverloadedImpl : Overloaded {
    override fun call(value: Int): Int = value + 1
    override fun call(value: String): String = "text:" + value
}
class NamedWrapper : Overloaded by OverloadedImpl()
fun makeLeft(): Left {
    println("left delegate")
    return LeftImpl(10)
}
fun makeRight(): Right {
    println("right delegate")
    return RightImpl()
}
fun deferred(delegate: Left): () -> Left = {
    object : Left by delegate {}
}
class CodegenAnonymousObjectInterfaceDelegationMembersHolder(val delegate: Left) {
    fun deferred(): () -> Left = { object : Left by delegate {} }
}

fun case_codegen_anonymous_object_interface_delegation_members() {
    val impl = CodegenAnonymousObjectInterfaceDelegationMembersImpl()
    val offset = 2
    val o = object : Child<Int> by impl {
        val own = 40
        override fun read(): Int = own + offset
        fun extra(): Int = value
    }
    println(o.read())
    println(o.readDefault())
    println(o.echo(11))
    println(o.value)
    o.value = 9
    println(impl.read())
    val typed: Parent<Int> = o
    println(typed.read())
    println(typed.value)
    println(o.extra())
    println(o.readDefault())

    val multiple = object : Right by makeRight(), Left by makeLeft() {
        val initial = right() + left()
        init { println("object init") }
    }
    println(multiple.initial)
    println(multiple.right())
    println(multiple.left())

    var current: Left = LeftImpl(1)
    val stored = object : Left by current {}
    current = LeftImpl(2)
    println(stored.left())
    println(current.left())
    val factory = deferred(LeftImpl(3))
    println(factory().left())
    println(CodegenAnonymousObjectInterfaceDelegationMembersHolder(LeftImpl(4)).deferred()().left())
    val nested = object : Left by (object : Left by LeftImpl(5) {}) {}
    println(nested.left())
    val nestedProperty = object : Child<Int> by (object : Child<Int> by impl {}) {}
    println(nestedProperty.value)
    nestedProperty.value = 12
    println(impl.value)
    val mixed = object : CodegenAnonymousObjectInterfaceDelegationMembersBase(6), Left by LeftImpl(7) {}
    println(mixed.base + mixed.left())
    val conditional = object : Left by (if (offset < 3) LeftImpl(8) else LeftImpl(9)), Right by RightImpl() {
        fun marker(): Int = 6
    }
    println(conditional.left() + conditional.right() + conditional.marker())
    val overloads = object : Overloaded by OverloadedImpl() {}
    println(overloads.call(1))
    println(overloads.call("x"))
    val overriddenOverload = object : Overloaded by OverloadedImpl() {
        override fun call(value: Int): Int = value + 20
    }
    println(overriddenOverload.call(1))
    println(overriddenOverload.call("y"))
    println(NamedWrapper().call("named"))
}

// Preserves source regression kuu_2876_inherited_class_property_itable.kt.
open class MutableBase {
    var size: Int = 56
}

interface MutableSize<T> {
    var size: T
}

class MutableSizeImpl : MutableSize<Int>, MutableBase()

interface ReadSize<T> {
    val size: T
}

open class ReadBase {
    val size: Int = 41
}

class ReadSizeImpl : ReadSize<Int>, ReadBase()

fun readSize(value: MutableSize<Int>): Int = value.size

fun writeSize(value: MutableSize<Int>, size: Int) {
    value.size = size
}

fun readInheritedVal(value: ReadSize<Int>): Int = value.size

fun case_codegen_kuu_2876_inherited_class_property_itable() {
    val concrete = MutableSizeImpl()
    println(concrete.size)

    val mutable: MutableSize<Int> = concrete
    println(readSize(mutable))
    writeSize(mutable, 57)
    println(readSize(mutable))

    val readable: ReadSize<Int> = ReadSizeImpl()
    println(readInheritedVal(readable))
}

// Preserves source regression interface_stored_property_dispatch.kt.
// BUG-141: reading an interface's stored/abstract property through an
// interface-typed receiver (object expression, named class, function
// parameter, or custom getter) must dispatch to the implementing getter via
// the interface itable instead of emitting an unresolved symbol.
interface Holder {
    val value: Int
}

interface StoredPropertyNamed {
    val name: String
}

class Impl : Holder {
    override val value: Int = 42
}

class Computed : Holder {
    override val value: Int
        get() = 7
}

fun makeObject(): Holder = object : Holder {
    override val value: Int = 1
}

fun makeObjectComputed(): Holder = object : Holder {
    override val value: Int
        get() = 2
}

fun readHolder(h: Holder): Int = h.value

fun makeNamed(): StoredPropertyNamed = object : StoredPropertyNamed {
    override val name: String = "kotlin"
}

private interface interfacepropertydefault1Holder { val value: Int }
private fun interfacepropertydefault1Make(): interfacepropertydefault1Holder = object : interfacepropertydefault1Holder { override val value: Int = 42 }
private fun caseObjectExpressionStoredPropertyReadThroughInterface() { println(interfacepropertydefault1Make().value) }

private interface interfacepropertydefault2Holder { val value: Int }
private class interfacepropertydefault2Impl : interfacepropertydefault2Holder { override val value: Int = 42 }
private fun interfacepropertydefault2Make(): interfacepropertydefault2Holder = interfacepropertydefault2Impl()
private fun caseNamedClassStoredPropertyReadThroughInterface() { println(interfacepropertydefault2Make().value) }

private interface interfacepropertydefault3Holder { val value: Int }
private class interfacepropertydefault3Impl : interfacepropertydefault3Holder { override val value: Int = 42 }
private fun interfacepropertydefault3UseHolder(h: interfacepropertydefault3Holder): Int = h.value
private fun caseInterfaceTypedParameterPropertyRead() { println(interfacepropertydefault3UseHolder(interfacepropertydefault3Impl())) }

private interface interfacepropertydefault4Holder { val value: Int }
private fun interfacepropertydefault4Make(): interfacepropertydefault4Holder = object : interfacepropertydefault4Holder { override val value: Int get() = 42 }
private fun caseCustomGetterPropertyReadThroughInterface() { println(interfacepropertydefault4Make().value) }

private interface interfacepropertydefault5Holder {
    val value: Int
    fun doubled(): Int = value * 2
    fun sum(other: interfacepropertydefault5Holder): Int = value + other.value
}
private class interfacepropertydefault5Impl : interfacepropertydefault5Holder { override val value: Int = 21 }
private fun caseImplicitReceiverPropertyReadInsideInterfaceDefaultMethod() {
    val holder: interfacepropertydefault5Holder = interfacepropertydefault5Impl()
    println(holder.doubled())
    println(holder.sum(interfacepropertydefault5Impl()))
}

fun case_codegen_interface_stored_property_dispatch() {
    println(makeObject().value)
    println(makeObjectComputed().value)
    println(readHolder(Impl()))
    println(readHolder(Computed()))
    val h: Holder = Impl()
    println(h.value)
    println(makeNamed().name)
}

// Preserves source regression kuu_2090_generic_interface_property_setter.kt.
interface CodegenKuu2090GenericInterfacePropertySetterA<T> { var v: T }
class CodegenKuu2090GenericInterfacePropertySetterB : CodegenKuu2090GenericInterfacePropertySetterA<String> { override var v: String = "x" }

fun case_codegen_kuu_2090_generic_interface_property_setter() {
    val b = CodegenKuu2090GenericInterfacePropertySetterB()
    b.v = "direct"
    println(b.v)

    val a: CodegenKuu2090GenericInterfacePropertySetterA<String> = b
    a.v = "OK"
    println(b.v)
}

open class DefaultArgumentBase { open fun f(x: Int = 1) = "A$x" }
class DefaultArgumentDerived : DefaultArgumentBase() { override fun f(x: Int) = "B$x" }
private enum class NullableEnumNameMode { FAST, SLOW }
private fun getNullableEnumName(): NullableEnumNameMode? = NullableEnumNameMode.SLOW
private fun caseNullableEnumNameOrdinal() {
    val m = getNullableEnumName()
    println("${m?.name} ${m?.ordinal}")
}

private enum class NullableEnumLabelMode(val tag: Int) { FAST(1), SLOW(2);
    fun label() = "L$tag"
}
private fun getNullableEnumLabel(): NullableEnumLabelMode? = NullableEnumLabelMode.SLOW
private fun caseNullableEnumMethods() {
    val m = getNullableEnumLabel()
    println(m?.label())
    if (m != null) println(m.label())
}

enum class NullableEnumBoundaryMode(val tag: Int) {
    FAST(1), SLOW(2);
    fun label(suffix: String = "!") = "L$tag$suffix"
    fun num() = tag
}
enum class NullableEnumBoundaryAction {
    FIRST { override fun label() = "first" },
    SECOND { override fun label() = "second" };
    abstract fun label(): String
}
class NullableEnumBoundaryPlain { fun label() = "plain" }
object NullableEnumBoundarySingle { fun label() = "single" }
fun nullableEnumBoundaryGetM(index: Int): NullableEnumBoundaryMode? = when (index) {
    0 -> NullableEnumBoundaryMode.FAST
    1 -> NullableEnumBoundaryMode.SLOW
    else -> null
}
fun nullableEnumBoundaryGetAction(): NullableEnumBoundaryAction? = NullableEnumBoundaryAction.SECOND
fun NullableEnumBoundaryMode?.nullableEnumBoundaryAsAny(): Any? = this
fun Any?.nullableEnumBoundaryEcho(): Any? = this
fun nullableEnumBoundarySuffix(): String { println("argument"); return "?" }
fun nullableEnumBoundaryShow(m: NullableEnumBoundaryMode?) {
    println("${m?.name} ${m?.ordinal} ${m?.tag}")
    println(m?.label())
    println(m?.num())
    println(m?.nullableEnumBoundaryAsAny())
    println(m?.nullableEnumBoundaryEcho())
    if (m != null) {
        println("${m.name} ${m.ordinal} ${m.tag} ${m.label()}")
        println(m.nullableEnumBoundaryAsAny())
    }
}
private fun caseNullableEnumUnwrapBoundaries() {
    nullableEnumBoundaryShow(nullableEnumBoundaryGetM(0))
    nullableEnumBoundaryShow(nullableEnumBoundaryGetM(1))
    nullableEnumBoundaryShow(nullableEnumBoundaryGetM(2))
    println(nullableEnumBoundaryGetM(2)?.label(nullableEnumBoundarySuffix()))
    val action = nullableEnumBoundaryGetAction()
    println(action?.label())
    if (action != null) println(action.label())
    println(NullableEnumBoundaryMode.FAST.label())
    println(NullableEnumBoundaryMode.SLOW.name)
    println(NullableEnumBoundaryMode.FAST.num())
    val plain: NullableEnumBoundaryPlain? = NullableEnumBoundaryPlain()
    println(plain?.label())
    val single: NullableEnumBoundarySingle? = NullableEnumBoundarySingle
    println(single?.label())
}

private fun caseClassOverrideInheritsBaseDefaultArgument() {
    val a: DefaultArgumentBase = DefaultArgumentDerived()
    println(a.f())
    println(a.f(2))
    println(DefaultArgumentDerived().f())
    println(DefaultArgumentBase().f())
}

interface DefaultArgumentInterface { fun m(x: Int = 5): String }
class DefaultArgumentImpl : DefaultArgumentInterface { override fun m(x: Int) = "IC$x" }
private fun caseInterfaceOverrideInheritsBaseDefaultArgument() {
    val i: DefaultArgumentInterface = DefaultArgumentImpl()
    println(i.m())
    println(DefaultArgumentImpl().m())
    println(DefaultArgumentImpl().m(9))
}

class CapturingIteratorOwner(private val limit: Int) : MutableIterable<Int> {
    override fun iterator(): MutableIterator<Int> {
        return object : MutableIterator<Int> {
            var index = 0

            override fun hasNext(): Boolean = index < limit
            override fun next(): Int = index++
            override fun remove() {}
        }
    }
}

open class ObjCtor1Multi {
    val label: String
    constructor(v: Int) { label = "int:" + v }
    constructor(s: String) { label = "str:" + s }
    open fun describe(): String = "base:" + label
}
fun objectCtor1MakeFromInt(v: Int): ObjCtor1Multi = object : ObjCtor1Multi(v) {
    override fun describe(): String = "over:" + label
}
fun objectCtor1MakeFromString(s: String): ObjCtor1Multi = object : ObjCtor1Multi(s) {
    override fun describe(): String = "over:" + label
}
private fun caseObjectLiteralSuperCtorOverload() {
    println(objectCtor1MakeFromInt(7).describe())
    println(objectCtor1MakeFromString("hi").describe())
}

open class ObjCtor2Base(val v: Int) { open fun f(): String = "base:" + v }
fun objectCtor2Make(x: Int): () -> ObjCtor2Base = { object : ObjCtor2Base(x) { override fun f(): String = "anon:" + v } }
private fun caseObjectLiteralLambdaSuperCtorCapture() {
    val factory = objectCtor2Make(42)
    val obj = factory()
    println(obj.v)
    println(obj.f())
}

open class ObjCtor3Fixed {
    val answer: Int = 42
    open fun describe(): String = "Fixed(" + answer + ")"
}
fun objectCtor3MakeFixed(): ObjCtor3Fixed = object : ObjCtor3Fixed() {}
class extensionDelegate1_A
class extensionDelegate1_Delegate {
    operator fun getValue(thisRef: extensionDelegate1_A, property: KProperty<*>): Int = 1
}

val extensionDelegate1_A.prop: Int by extensionDelegate1_Delegate()

private fun case_migrated_top_level_extension_receiver_delegate() {
    println(extensionDelegate1_A().prop)
}

class extensionDelegate2_Delegate {
    operator fun getValue(thisRef: extensionDelegate2_A, property: KProperty<*>): Int = 1
}

val extensionDelegate2_A.prop: Int by extensionDelegate2_Delegate()

class extensionDelegate2_A

private fun case_migrated_late_extension_receiver_delegate() {
    println(extensionDelegate2_A().prop)
}

class extensionDelegate3_C(val x: String)

val extensionDelegateTopX = "O"
val extensionDelegateTopY by ::extensionDelegateTopX
val extensionDelegateTopZ by extensionDelegate3_C("K")::x

class extensionDelegate3_A {
    var x: String = "start"
}

val extensionDelegate3_anyA: Any = extensionDelegate3_A()

class extensionDelegate3_CastDelegate {
    var y by (extensionDelegate3_anyA as extensionDelegate3_A)::x
}

class extensionDelegate3_ConstructorParameterDelegate(c: extensionDelegate3_C) {
    val x by c::x
}

fun extensionDelegate3_smartCastDelegate(a: Any): String {
    if (a !is extensionDelegate3_A) return "FAIL 0: $a"
    class LocalDelegate {
        var y by a::x
    }
    val delegate = LocalDelegate()
    if (delegate.y != "start") return "FAIL 1: ${delegate.y}"
    delegate.y = "K"
    return "O" + a.x
}

fun extensionDelegate3_box(): String {
    val castDelegate = extensionDelegate3_CastDelegate()
    if (castDelegate.y != "start") return "FAIL 2: ${castDelegate.y}"
    castDelegate.y = "K"
    val castResult = "O" + (extensionDelegate3_anyA as extensionDelegate3_A).x
    val smartCastResult = extensionDelegate3_smartCastDelegate(extensionDelegate3_A())
    val referenced = extensionDelegateTopY + extensionDelegateTopZ
    val constructorParameter = extensionDelegate3_ConstructorParameterDelegate(extensionDelegate3_C("OK")).x
    return if (castResult + smartCastResult + referenced + constructorParameter == "OKOKOKOK") "OK" else "FAIL"
}

private fun case_migrated_delegated_property_reference_bound_cast_receivers() {
    println(extensionDelegate3_box())
}

class extensionDelegate4_B(val prop: String) {
    val extensionDelegate4_B.alias: String by ::prop
}

fun extensionDelegate4_box(): String {
    val sameTypeResult = with(extensionDelegate4_B("OK")) { extensionDelegate4_B("fail").alias }
    return if (sameTypeResult == "OK") "OK" else "FAIL"
}

private fun case_migrated_member_extension_receiver_property_delegate() {
    println(extensionDelegate4_box())
}

var extensionDelegate5_sideEffect = "Fail"

object extensionDelegate5_Property {
    init {
        extensionDelegate5_sideEffect = "OK"
    }

    const val PROPERTY_VALUE: String = "O"
}

const val extensionDelegate5_TOP_LEVEL_PROPERTY_VALUE: String = "K"

val extensionDelegate5_value1: String by extensionDelegate5_Property::PROPERTY_VALUE
val extensionDelegate5_value2: String by ::extensionDelegate5_TOP_LEVEL_PROPERTY_VALUE

fun extensionDelegate5_box(): String {
    if (extensionDelegate5_sideEffect != "OK") return "Object initialization failed"
    return extensionDelegate5_value1 + extensionDelegate5_value2
}

private fun conditionalDelegateFoo(): Int = 1
private fun conditionalDelegateBar(): Int = 2
private class ConditionalCallableDelegateTest(b: Boolean) {
    val test_1 by lazy { val a = if (b) { ::conditionalDelegateFoo } else { ::conditionalDelegateBar }; a }
    val test_2 by lazy { val a = if (b) ::conditionalDelegateFoo else ::conditionalDelegateBar; a }
    val test_3 by lazy { val a = when { b -> { ::conditionalDelegateFoo } else -> { ::conditionalDelegateBar } }; a }
}
private fun caseCallableReferencesInConditionalLazyDelegates() {
    println(ConditionalCallableDelegateTest(true).test_1())
    println(ConditionalCallableDelegateTest(false).test_1())
    println(ConditionalCallableDelegateTest(true).test_2())
    println(ConditionalCallableDelegateTest(false).test_2())
    println(ConditionalCallableDelegateTest(true).test_3())
    println(ConditionalCallableDelegateTest(false).test_3())
}

private class StringProp {
    operator fun getValue(thisRef: Any?, property: Any?): String = "hello"
}
private fun caseLocalCustomDelegateReturnsString() {
    val x by StringProp()
    println(x)
}

private class IntProp {
    operator fun getValue(thisRef: Any?, property: Any?): Int = 42
}
private fun caseLocalCustomDelegateReturnsUnboxedInt() {
    val x by IntProp()
    println(x)
    println(x + 1)
}

private class MyLazy<T>(private val initializer: () -> T) {
    private var cached: Any? = null
    private var done: Boolean = false
    operator fun getValue(thisRef: Any?, property: KProperty<*>): T {
        if (!done) { cached = initializer(); done = true }
        @Suppress("UNCHECKED_CAST")
        return cached as T
    }
}
private fun <T> myLazy(initializer: () -> T): MyLazy<T> = MyLazy(initializer)
private var trailingLambdaEvaluations = 0
private val trailingLambdaTop: String by MyLazy { val value = "top"; value }
private val trailingLambdaEvaluated: Int by myLazy { trailingLambdaEvaluations = trailingLambdaEvaluations + 1; trailingLambdaEvaluations }
private val trailingLambdaParenthesizedCtor: String by MyLazy({ "parenthesized-ctor" })
private val trailingLambdaParenthesizedFactory: String by myLazy({ "parenthesized-factory" })
private class TrailingLambdaDelegateBox(val prefix: String) {
    val member: String by myLazy { val value = prefix; value + "-member" }
}
private fun trailingLambdaLocal(prefix: String): String {
    val value: String by myLazy { val localValue = prefix; localValue + "-local" }
    return value
}
private fun caseTrailingLambdaDelegatesAcrossPropertyScopes() {
    println(trailingLambdaTop)
    println(trailingLambdaEvaluated)
    println(trailingLambdaEvaluated)
    println(trailingLambdaEvaluations)
    println(TrailingLambdaDelegateBox("member").member)
    println(trailingLambdaLocal("capture"))
    println(trailingLambdaParenthesizedCtor)
    println(trailingLambdaParenthesizedFactory)
}

private fun case_migrated_constant_property_reference_delegate() {
    println(extensionDelegate5_box())
}

class extensionDelegate6_Z(var x: String = "OK")

operator fun extensionDelegate6_Z.getValue(thisRef: Any?, property: Any?): extensionDelegate6_Z = this
operator fun extensionDelegate6_Z.setValue(thisRef: Any?, property: Any?, value: extensionDelegate6_Z) { this.x = value.x }

interface extensionDelegate6_WithCompanion {
    companion object {
        val instance: extensionDelegate6_Z by extensionDelegate6_Z()
        var y by instance::x
    }
}

object extensionDelegate6_WithObject {
    val instance: extensionDelegate6_Z by extensionDelegate6_Z()
    val y by instance::x
}

class extensionDelegate6_D {
    var y: String = "initial"
}

class extensionDelegate6_E

class extensionDelegate6_BoundExtensionDelegate {
    val d = extensionDelegate6_D()
    var extensionDelegate6_E.x: String by d::y
}

val String.extensionDelegate6_foo: String
    get() = this

abstract class extensionDelegate6_Base {
    abstract val x: String
    val y by x::extensionDelegate6_foo
}

var extensionDelegate6_storage = "OK"

class extensionDelegate6_Derived : extensionDelegate6_Base() {
    override var x: String
        get() = extensionDelegate6_storage
        set(value) { extensionDelegate6_storage = value }
}

fun extensionDelegate6_box(): String {
    extensionDelegate6_WithCompanion.y = "C"
    val receiver = extensionDelegate6_E()
    val boundResult = with(extensionDelegate6_BoundExtensionDelegate()) {
        receiver.x = "B"
        receiver.x
    }
    val result = extensionDelegate6_WithCompanion.y + extensionDelegate6_WithObject.y + extensionDelegate6_Derived().y + boundResult
    return if (result == "COKOKB") "OK" else result
}

private fun case_migrated_companion_open_bound_property_delegates() {
    println(extensionDelegate6_box())
}

class extensionDelegate7_Delegate {
    operator fun getValue(thisRef: extensionDelegate7_F.A, property: KProperty<*>): Int = 1
}

class extensionDelegate7_F {
    val A.prop: Int by extensionDelegate7_Delegate()

    class A

    fun value(): Int = A().prop
}

private fun case_migrated_member_extension_receiver_delegate() {
    println(extensionDelegate7_F().value())
}

private fun caseEmptyObjectLiteralNoCtorArgs() {
    val fixed = objectCtor3MakeFixed()
    println(fixed.answer)
    println(fixed.describe())
}

open class ObjCtor4Counter(val start: Int) { val doubled: Int = start * 2 }
fun objectCtor4MakeLater(start: Int): () -> ObjCtor4Counter = { object : ObjCtor4Counter(start) {} }
private fun caseEmptyObjectLiteralLambdaCapture() {
    val counter = objectCtor4MakeLater(11)()
    println(counter.start)
    println(counter.doubled)
}

interface ObjCtor5Tagged
open class ObjCtor5Counter(val start: Int) { open fun describe(): String = "Counter(" + start + ")" }
open class ObjCtor5Holder<V>(val item: V)
fun objectCtor5MakeTagged(): ObjCtor5Tagged = object : ObjCtor5Tagged {}
fun objectCtor5MakeHolder(v: Int): ObjCtor5Holder<Int> = object : ObjCtor5Holder<Int>(v) {}
fun objectCtor5MakeBoth(n: Int): ObjCtor5Counter = object : ObjCtor5Counter(n), ObjCtor5Tagged {}
private fun caseEmptyObjectLiteralSupertypeRegistration() {
    val anyTagged: Any = objectCtor5MakeTagged()
    println(anyTagged is ObjCtor5Tagged)
    println(objectCtor5MakeHolder(8).item)
    val both = objectCtor5MakeBoth(3)
    println(both.describe())
    println(both is ObjCtor5Tagged)
}

private fun caseObjectLiteralCapturesPrimaryConstructorProperty() {
    val iterator: MutableIterator<Int> = CapturingIteratorOwner(3).iterator()
    println(iterator.hasNext())
    println(iterator.next())
    println(iterator.hasNext())
    println(iterator.next())
    println(iterator.hasNext())
    println(iterator.next())
    println(iterator.hasNext())
}

class C { fun f(): Int = 1 }

fun viaCollection(xs: Collection<Any?>): List<String> = xs.filterIsInstance<String>()
fun viaSet(xs: Set<Any?>): List<Int> = xs.filterIsInstance<Int>()
fun viaIterable(xs: Iterable<Any?>): List<String> = xs.filterIsInstance<String>()

private fun caseFilterIsInstanceOnCollectionAndSetReceiversLinks() {
    println(viaCollection(setOf("a", 1, null, "b")))
    println(viaSet(setOf("a", 1, 2)))
    println(viaIterable(listOf("x", 3)))
    println(C::class.members.filterIsInstance<kotlin.reflect.KFunction<*>>().any { it.name == "f" })
}

open class ParityHashMapSubclassObjectLiteralIndexedAssignmentA : HashMap<String, String>()
fun box(): String {
    (object : ParityHashMapSubclassObjectLiteralIndexedAssignmentA() {})["OK"] = "OK"
    val a = object : ParityHashMapSubclassObjectLiteralIndexedAssignmentA() {}
    a["OK"] = "OK"
    return a["OK"]!!
}
private fun caseHashMapSubclassObjectLiteralIndexedAssignment() { println(box()) }

private fun caseLinkedHashMapPropertiesPreserveInsertionOrder() {
    val map: LinkedHashMap<Int, String> = linkedMapOf(3 to "c", 1 to "a", 2 to "b")
    println(map.size)
    println(map.keys.joinToString(","))
    println(map.values.joinToString(","))
    println(map.entries.size)
}

open class VirtualFixture1Animal {
    open fun speak(): String = "base"
}
class VirtualFixture1Dog : VirtualFixture1Animal() {
    override fun speak(): String = "dog"
}
class VirtualFixture1Cat : VirtualFixture1Animal() {
    override fun speak(): String = "cat"
}
fun VirtualFixture1callSpeak(animal: VirtualFixture1Animal): String = animal.speak()
// KUU-1966: a nested singleton's String override must satisfy the erased T-return ABI.
abstract class NestedGenericReturnBase<T : Any> {
    abstract fun conv(s: String): T
    abstract fun name(): String
    abstract fun num(): Int
}
class NestedGenericReturnHolder { object S : NestedGenericReturnBase<String>() {
    override fun conv(s: String) = s
    override fun name() = "objname"
    override fun num() = 7
} }
fun caseNestedGenericReturnDispatch() {
    val b: NestedGenericReturnBase<String> = NestedGenericReturnHolder.S
    println("conv=${b.conv("hi")}")
    println("name=${b.name()}")
    println("num=${b.num()}")
}


// KUU-947: block-bodied interface methods must be executable defaults.
interface BlockBodyInterface {
    fun f(): Int { return 1 }
}

class BlockBodyDefault : BlockBodyInterface

class BlockBodyOverride : BlockBodyInterface {
    override fun f(): Int = 7
}

interface BlockBodyChild : BlockBodyInterface {
    override fun f(): Int { return 3 }
}

open class BlockBodyBase : BlockBodyChild
class BlockBodyDerived : BlockBodyBase()

fun blockBodyInvoke(value: BlockBodyInterface): Int = value.f()

interface BlockBodyOperations {
    fun read(): Int
    fun compute(value: Int): Int { return read() + value }
    fun label(name: String): String { return "$name:${compute(1)}" }
}

class BlockBodyImplementation : BlockBodyOperations {
    override fun read(): Int = 40
}

fun caseInterfaceBlockBodyDispatch() {
    println(BlockBodyDefault().f())
    println(blockBodyInvoke(BlockBodyDefault()))
    println(blockBodyInvoke(BlockBodyOverride()))
    println(BlockBodyDerived().f())
    println(blockBodyInvoke(BlockBodyDerived()))
    println(blockBodyInvoke(object : BlockBodyInterface {}))

    val operations: BlockBodyOperations = BlockBodyImplementation()
    println(operations.compute(2))
    println(operations.label("total"))
    println(BlockBodyImplementation().compute(3))
}

private fun casePortableOpenClassVirtualDispatchRuntime() {
    println(VirtualFixture1callSpeak(VirtualFixture1Dog()))
    println(VirtualFixture1callSpeak(VirtualFixture1Cat()))
    println(VirtualFixture1callSpeak(VirtualFixture1Animal()))
}

open class VirtualFixture2Base(val value: Int) {
    override fun toString(): String = "b" + value
}
class VirtualFixture2Child(value: Int) : VirtualFixture2Base(value) {
    override fun toString(): String = "c" + value
}
private fun casePortableOpenClassToStringVtableABI() {
    println(VirtualFixture2Base(7))
    println(VirtualFixture2Base(7).toString())
    val widened: VirtualFixture2Base = VirtualFixture2Child(8)
    println(widened)
}

interface VirtualFixture3Box<T> {
    fun get(): T
}
abstract class VirtualFixture3AbstractBox<T> : VirtualFixture3Box<T> {
    abstract fun compute(): T
    override fun get(): T = compute()
}
class VirtualFixture3IntBox(val v: Int) : VirtualFixture3AbstractBox<Int>() {
    override fun compute(): Int = v
}
fun VirtualFixture3accept(b: VirtualFixture3Box<Int>): Int = b.get()
private fun casePortableInheritedInterfaceItableDispatchRuntime() {
    val box = VirtualFixture3IntBox(7)
    println(box.get())
    println(VirtualFixture3accept(box))
}

abstract class VirtualFixture4Greeter {
    abstract fun name(): String
    fun greet(): String = "hello " + name()
}
class VirtualFixture4Named : VirtualFixture4Greeter() {
    override fun name(): String = "world"
}
private fun casePortableUnqualifiedSelfCallDispatchRuntime() {
    println(VirtualFixture4Named().greet())
}

private fun caseMapDestructuringUnboxesPrimitiveValues() {
    val edgeWeights = mapOf("B" to 7.0)
    for ((vertex, edgeWeight) in edgeWeights) {
        println("$vertex: ${5.0 + edgeWeight}")
    }
}

object Foo {
    var log = ""
    var x: Int
        get() = 0
        set(value) { log += "s" }
    fun writeImplicitly(): Int {
        x = 5
        return x
    }
}

object Delegated {
    val z: Int by lazy { 7 }
}

fun ObjectAccessorOracle1mk(): Iterator<Int> = object : Iterator<Int> {
    var i = 0
    override fun hasNext(): Boolean = i < 3
    override fun next(): Int { i = i + 1; return i }
}
private fun casePortableObjectLiteralSemicolonBody() {
    val it = ObjectAccessorOracle1mk()
    while (it.hasNext()) { println(it.next()) }
}

open class ObjectAccessorOracle2Base { open fun r(): String = "base" }
fun ObjectAccessorOracle2mk(): ObjectAccessorOracle2Base = object : ObjectAccessorOracle2Base() {
    val viaLambda: Int = run { val a = 1; a + 41 }
    fun computed(): Int { val b = 2; return b * 21 }
    override fun r(): String = "" + viaLambda + "/" + computed()
}
private fun casePortableObjectLiteralNestedSemicolons() { println(ObjectAccessorOracle2mk().r()) }

open class ObjectAccessorOracle3Ticker(val step: Int) { open fun r(): String = "base" }
fun ObjectAccessorOracle3mk(s: Int): ObjectAccessorOracle3Ticker = object : ObjectAccessorOracle3Ticker(s) {
    val seed: Int = 7
    val fromSibling: Int get() = seed + 1
    val fromInherited: Int get() = step * 2
    override fun r(): String = "" + fromSibling + "/" + fromInherited
}
private fun casePortableObjectLiteralGetterSiblingInherited() {
    println(ObjectAccessorOracle3mk(4).r())
    val direct = object : ObjectAccessorOracle3Ticker(4) { val doubled: Int get() = step * 2 }
    println(direct.doubled)
}

open class ObjectAccessorOracle4B { open fun r(): String = "base" }
fun ObjectAccessorOracle4mk(): ObjectAccessorOracle4B = object : ObjectAccessorOracle4B() {
    var backing: Int = 0
    var viaSetter: Int
        get() = backing * 10
        set(v) { backing = v + 1 }
    var viaField: Int = 0
        get() = field * 100
        set(v) { field = v + 2 }
    override fun r(): String {
        viaSetter = 3
        viaField = 1
        return "" + viaSetter + "/" + viaField
    }
}
private fun casePortableObjectLiteralCustomSetter() { println(ObjectAccessorOracle4mk().r()) }

open class ObjectAccessorOracle5B { open fun r(): String = "base" }
fun ObjectAccessorOracle5make(x: Int): ObjectAccessorOracle5B = object : ObjectAccessorOracle5B() {
    val tripled: Int get() = x * 3
    override fun r(): String = "" + tripled
}
fun ObjectAccessorOracle5makeLater(x: Int): () -> ObjectAccessorOracle5B = { object : ObjectAccessorOracle5B() {
    val tripled: Int get() = x * 3
    override fun r(): String = "" + tripled
} }
private fun casePortableObjectLiteralAccessorCapture() {
    println(ObjectAccessorOracle5make(5).r())
    println(ObjectAccessorOracle5makeLater(6)().r())
    val local = 7
    val direct = object { val tripled: Int get() = local * 3 }
    println(direct.tripled)
}

private fun caseNamedObjectImplicitSetterAndLazyDelegateAccess() {
    println(Foo.writeImplicitly())
    println(Foo.log)
    println(Delegated.z)
    println(Delegated.z)
}

private fun caseHashMapPropertiesDoNotUseNominalVtable() {
    val map: HashMap<Int, String> = hashMapOf(1 to "a")
    println(map.size)
    println(map.keys.joinToString(","))
    println(map.values.joinToString(","))
    println(map.entries.size)
}

private fun caseMapViewIterationUsesRuntimeLinks() {
    val m = mapOf("k" to "v")
    for (e in m.entries) { println("e:${e.key}->${e.value}") }
    for (k in m.keys) { println("k:$k") }
    for (v in m.values) { println("v:$v") }
    val mm = mutableMapOf("a" to 1)
    for (e in mm.entries) { println("me:${e.key}->${e.value}") }
}

private fun caseEdgeLazyOfValueRead() {
    val value = lazyOf(42)
    println(value.value)
}

private fun caseEdgeLazyBlockValueRead() {
    val value: Lazy<Int> = lazy { 42 }
    println(value.value)
}

private fun caseEdgeDirectLazyCallValueRead() {
    val value = lazy { 42 }
    println(value.value)
}

private fun caseEdgeLazyBlockCapturingOuterVariable() {
    val base = 40
    val value = lazy { base + 2 }
    println(value.value)
}

private fun caseEdgeExplicitlyTypedLazyOfValueRead() {
    val value: Lazy<Int> = lazyOf(99)
    println(value.value)
}

private fun caseEdgeObjectLiteralLazyDelegateBothReceivers() {
    val o = object {
        val x: Int by lazy { 42 }
        fun show(): Int = x
    }
    println(o.x)
    println(o.show())
}

private fun caseEdgeObjectLiteralLazyDelegateCapturesOuterLocal() {
    val base = 20
    val captured = object {
        val x: Int by lazy { base + 1 }
        fun show(): Int = x
    }
    println(captured.x)
    println(captured.show())
}

class EdgeLocalDelegateBooleanBooleanProp {
    operator fun getValue(thisRef: Any?, property: Any?): Boolean = true
}
private fun caseEdgeLocalDelegateBoolean() {
    val x by EdgeLocalDelegateBooleanBooleanProp()
    println(x)
    println(!x)
}

class EdgeMemberLazyDelegateCapturesLabelFoo(val label: String) {
    val x by lazy { label }
}
private fun caseEdgeMemberLazyDelegateCapturesLabel() {
    val a = EdgeMemberLazyDelegateCapturesLabelFoo("a")
    println(a.x)
}

class EdgeMemberLazyDelegateUsesTypedInstanceStateFoo {
    var count = 0
    fun next(): Int {
        count += 1
        return count
    }
    val x: Int by lazy { next() + count }
}
private fun caseEdgeMemberLazyDelegateUsesTypedInstanceState() {
    val foo = EdgeMemberLazyDelegateUsesTypedInstanceStateFoo()
    println(foo.x)
    println(foo.x)
    println(foo.count)
}

class EdgeMemberLazyDelegatePerInstanceStorageFoo(val label: String) {
    val x by lazy { label }
}
private fun caseEdgeMemberLazyDelegatePerInstanceStorage() {
    val a = EdgeMemberLazyDelegatePerInstanceStorageFoo("a")
    val b = EdgeMemberLazyDelegatePerInstanceStorageFoo("b")
    println(a.x)
    println(b.x)
}

class EdgeLocalProvideDelegateStringStrDelegate(private val v: String) {
    operator fun getValue(thisRef: Any?, property: KProperty<*>): String = v
}
class EdgeLocalProvideDelegateStringStrFactory(private val v: String) {
    operator fun provideDelegate(thisRef: Any?, prop: KProperty<*>): EdgeLocalProvideDelegateStringStrDelegate = EdgeLocalProvideDelegateStringStrDelegate(v.uppercase())
}
private open class DelegatedStorageBase
private object DelegatedStorageO : DelegatedStorageBase()
private object DelegatedStorageK : DelegatedStorageBase()

private class DelegatedStorageValue(private val value: String) {
    operator fun getValue(thisRef: DelegatedStorageBase, property: Any): String = value
}

private val DelegatedStorageO.prop by DelegatedStorageValue("O")
private val DelegatedStorageK.prop by DelegatedStorageValue("K")

private fun caseSameNamedExtensionDelegatesSeparateStorage() {
    print(DelegatedStorageO.prop + DelegatedStorageK.prop)
}

private val delegatedReferenceTopLevel: String.() -> String = { this }
private val String.delegatedReferenceGetter: String.() -> String
    get() = { this + this@delegatedReferenceGetter }

private val String.delegatedReferenceExtension: String.() -> String by String::delegatedReferenceGetter
private val String.delegatedReferenceFunction: (String) -> String by String::delegatedReferenceGetter

private fun caseDelegatedExtensionPropertyReferenceDelegate() {
    val a: (String) -> String by ::delegatedReferenceTopLevel
    val b: String.() -> String by ::delegatedReferenceTopLevel
    print(a("1") + "2".b() + "4".delegatedReferenceExtension("3") + "6".delegatedReferenceFunction("5"))
}

private class MutablePropertyRefReceiver { var x: String = "Fail" }

private class MutablePropertyRefOwner {
    var MutablePropertyRefReceiver.y: String by MutablePropertyRefReceiver::x

    fun setAndRead(a: MutablePropertyRefReceiver): String {
        a.y = "OK"
        return a.y
    }
}

private fun caseMemberExtensionDelegateMutablePropertyRef() {
    print(MutablePropertyRefOwner().setAndRead(MutablePropertyRefReceiver()))
}

private fun caseEdgeLocalProvideDelegateString() {
    val name by EdgeLocalProvideDelegateStringStrFactory("hello")
    println(name)
}

class EdgeLocalProvideDelegateVarSetValueIntBox(private var stored: Int) {
    operator fun getValue(thisRef: Any?, property: KProperty<*>): Int = stored
    operator fun setValue(thisRef: Any?, property: KProperty<*>, newValue: Int) { stored = newValue }
}
class EdgeLocalProvideDelegateVarSetValueIntBoxFactory(private val initial: Int) {
    operator fun provideDelegate(thisRef: Any?, prop: KProperty<*>): EdgeLocalProvideDelegateVarSetValueIntBox = EdgeLocalProvideDelegateVarSetValueIntBox(initial)
}
private fun caseEdgeLocalProvideDelegateVarSetValue() {
    var counter by EdgeLocalProvideDelegateVarSetValueIntBoxFactory(10)
    println(counter)
    counter = 42
    println(counter)
    counter = counter + 1
    println(counter)

    // The custom delegate is evaluated once, even when its source local is reassigned.
    var backing = EdgeLocalProvideDelegateVarSetValueIntBox(10)
    val original = backing
    val originalObserve by original
    val readOnly by backing
    var readWrite by backing
    backing = EdgeLocalProvideDelegateVarSetValueIntBox(20)
    println(readOnly)
    readWrite = 42
    val stable by backing
    println("${readOnly}:${readWrite}:${originalObserve}:${stable}")
}

class EdgeTopLevelProvideDelegateStillWorksStrDelegate(private val v: String) {
    operator fun getValue(thisRef: Any?, property: KProperty<*>): String = v
}
class EdgeTopLevelProvideDelegateStillWorksStrFactory(private val v: String) {
    operator fun provideDelegate(thisRef: Any?, prop: KProperty<*>): EdgeTopLevelProvideDelegateStillWorksStrDelegate = EdgeTopLevelProvideDelegateStillWorksStrDelegate(v.uppercase())
}
val edgeProvidedTopName by EdgeTopLevelProvideDelegateStillWorksStrFactory("hi")
private fun caseEdgeTopLevelProvideDelegateStillWorks() {
    println(edgeProvidedTopName)
}

class EdgeMemberProvideDelegateResolvedOperatorStrDelegate(private val value: String) {
    operator fun getValue(thisRef: Any?, property: KProperty<*>): String = value
}
class EdgeMemberProvideDelegateResolvedOperatorStrFactory(private val value: String) {
    operator fun provideDelegate(thisRef: Any?, property: KProperty<*>): EdgeMemberProvideDelegateResolvedOperatorStrDelegate =
        EdgeMemberProvideDelegateResolvedOperatorStrDelegate(value.uppercase())
}
class EdgeMemberProvideDelegateResolvedOperatorHolder {
    val name by EdgeMemberProvideDelegateResolvedOperatorStrFactory("member")
}
private fun caseEdgeMemberProvideDelegateResolvedOperator() {
    println(EdgeMemberProvideDelegateResolvedOperatorHolder().name)
}

class EdgeMemberDelegateIntStillWorksIntProp {
    operator fun getValue(thisRef: Any?, property: Any?): Int = 42
}
class EdgeMemberDelegateIntStillWorksHolder {
    val x by EdgeMemberDelegateIntStillWorksIntProp()
}
private fun caseEdgeMemberDelegateIntStillWorks() {
    val h = EdgeMemberDelegateIntStillWorksHolder()
    println(h.x)
    println(h.x + 1)
}

class EdgeMemberObservableDelegateUser {
    var name: String by Delegates.observable("initial") { _, old, new ->
        println("changed from $old to $new")
    }
}

private fun caseEdgeMemberObservableDelegate() {
    val u = EdgeMemberObservableDelegateUser()
    u.name = "hello"
    println(u.name)
    u.name = "world"
    println(u.name)
}

class EdgeMemberObservableDelegateIntValuesCounter {
    var value: Int by Delegates.observable(1) { _, old, new ->
        println("obs:$old->$new")
    }
}

private fun caseEdgeMemberObservableDelegateIntValues() {
    val c = EdgeMemberObservableDelegateIntValuesCounter()
    c.value = 2
    c.value = 5
    println(c.value)
}

class EdgeMemberVetoableDelegateCounter {
    var value: Int by Delegates.vetoable(0) { _, _, new -> new >= 0 }
}

private fun caseEdgeMemberVetoableDelegate() {
    val c = EdgeMemberVetoableDelegateCounter()
    c.value = 5
    println(c.value)
    c.value = -1
    println(c.value)
    c.value += 3
    println(c.value)
}

class EdgeMemberDelegateCallbackCaptureCounter(val label: String, val minimum: Int) {
    var callbackCount: Int = 0
    var observed: Int by Delegates.observable(1) { _, old, new ->
        callbackCount += 1
        println("$label:$old->$new:$callbackCount")
    }
    var guarded: Int by Delegates.vetoable(0) { _, _, new ->
        println("$label:check:$new")
        new >= minimum
    }
}

private fun caseEdgeMemberDelegateCallbackCapture() {
    val a = EdgeMemberDelegateCallbackCaptureCounter("a", 2)
    val b = EdgeMemberDelegateCallbackCaptureCounter("b", 5)
    a.observed = 3
    b.observed = 4
    println(a.callbackCount)
    println(b.callbackCount)
    a.guarded = 1
    a.guarded = 2
    println(a.guarded)
    b.guarded = 4
    b.guarded = 5
    println(b.guarded)
}

class EdgeMemberNotNullDelegateBox {
    var value: String by Delegates.notNull()
}

private fun caseEdgeMemberNotNullDelegate() {
    val b = EdgeMemberNotNullDelegateBox()
    b.value = "abc"
    println(b.value)
    b.value = "def"
    println(b.value)
}

var edgeObservableTopName: String by Delegates.observable("t0") { _, old, new -> println("top $old->$new") }
var topCount: Int by Delegates.vetoable(1) { _, _, new -> new > 0 }
var topLate: Int by Delegates.notNull()

private fun caseEdgeTopLevelStdlibDelegates() {
    edgeObservableTopName = "t1"
    println(edgeObservableTopName)
    topCount = 9
    println(topCount)
    topCount = -5
    println(topCount)
    topLate = 3
    println(topLate)
}

class EdgeObjectLiteralCustomDelegateReadWriteCompoundIntBox(var v: Int) {
    operator fun getValue(thisRef: Any?, property: KProperty<*>): Int = v
    operator fun setValue(thisRef: Any?, property: KProperty<*>, value: Int) {
        v = value
    }
}

private fun caseEdgeObjectLiteralCustomDelegateReadWriteCompound() {
    val m = object {
        var count: Int by EdgeObjectLiteralCustomDelegateReadWriteCompoundIntBox(7)
        fun read(): Int = count
        fun bump() { count += 1 }
    }
    println(m.count)
    m.count = 8
    println(m.count)
    println(m.read())
    m.bump()
    println(m.count)
}

class EdgeComparisonOperatorsUserDefinedCompareToThroughGenericBoundVersion(val major: Int, val minor: Int) : Comparable<EdgeComparisonOperatorsUserDefinedCompareToThroughGenericBoundVersion> {
    override fun compareTo(other: EdgeComparisonOperatorsUserDefinedCompareToThroughGenericBoundVersion): Int {
        val byMajor = major.compareTo(other.major)
        return if (byMajor != 0) byMajor else minor.compareTo(other.minor)
    }
}

fun <T : Comparable<T>> largerForComparisonOperatorsUserDefinedCompareToThroughGenericBound(a: T, b: T): T = if (a >= b) a else b

private fun caseEdgeComparisonOperatorsUserDefinedCompareToThroughGenericBound() {
    val v1 = EdgeComparisonOperatorsUserDefinedCompareToThroughGenericBoundVersion(1, 2)
    val v2 = EdgeComparisonOperatorsUserDefinedCompareToThroughGenericBoundVersion(1, 5)
    println(v1 < v2)
    println(v1 > v2)
    println(largerForComparisonOperatorsUserDefinedCompareToThroughGenericBound(v1, v2).minor)
    println(largerForComparisonOperatorsUserDefinedCompareToThroughGenericBound(v2, v1).minor)
}

interface EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesRanked : Comparable<EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesRanked> {
    val rank: Int
    override fun compareTo(other: EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesRanked): Int = rank.compareTo(other.rank)
}

class EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesBronze : EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesRanked {
    override val rank: Int = 1
}

class EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesGold : EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesRanked {
    override val rank: Int = 3
}

open class EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesAnimal : Comparable<EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesAnimal> {
    open fun weight(): Int = 10
    override fun compareTo(other: EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesAnimal): Int = weight().compareTo(other.weight())
}

class EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesElephant : EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesAnimal() {
    override fun weight(): Int = 100
}

fun <T : Comparable<T>> largerForComparisonOperatorsCompareToAcrossRelatedRuntimeTypes(a: T, b: T): T = if (a >= b) a else b

private fun caseEdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypes() {
    val bronze: EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesRanked = EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesBronze()
    val gold: EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesRanked = EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesGold()
    println(largerForComparisonOperatorsCompareToAcrossRelatedRuntimeTypes(bronze, gold).rank)
    println(largerForComparisonOperatorsCompareToAcrossRelatedRuntimeTypes(gold, bronze).rank)

    val goldFirst: EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesRanked = EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesGold()
    val bronzeSecond: EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesRanked = EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesBronze()
    println(largerForComparisonOperatorsCompareToAcrossRelatedRuntimeTypes(bronzeSecond, goldFirst).rank)
    println(largerForComparisonOperatorsCompareToAcrossRelatedRuntimeTypes(goldFirst, bronzeSecond).rank)

    val animal: EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesAnimal = EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesAnimal()
    val elephant: EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesAnimal = EdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypesElephant()
    println(largerForComparisonOperatorsCompareToAcrossRelatedRuntimeTypes(animal, elephant).weight())
    println(largerForComparisonOperatorsCompareToAcrossRelatedRuntimeTypes(elephant, animal).weight())
    println(animal < elephant)
    println(elephant < animal)
}

interface EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderRanked : Comparable<EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderRanked> {
    val rank: Int
    override fun compareTo(other: EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderRanked): Int = rank.compareTo(other.rank)
}

class EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderBronze : EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderRanked {
    override val rank: Int = 1
}

class EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderGold : EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderRanked {
    override val rank: Int = 3
}

fun <T : Comparable<T>> largerForComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrder(a: T, b: T): T = if (a >= b) a else b

private fun caseEdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrder() {
    val gold: EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderRanked = EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderGold()
    val bronze: EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderRanked = EdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrderBronze()
    println(largerForComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrder(bronze, gold).rank)
    println(largerForComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrder(gold, bronze).rank)
}

class EdgeComparableMaxOfMinOfUserDefinedCompareToVersion(val major: Int, val minor: Int) : Comparable<EdgeComparableMaxOfMinOfUserDefinedCompareToVersion> {
    override fun compareTo(other: EdgeComparableMaxOfMinOfUserDefinedCompareToVersion): Int {
        val byMajor = major.compareTo(other.major)
        return if (byMajor != 0) byMajor else minor.compareTo(other.minor)
    }
    override fun toString(): String = "$major.$minor"
}

private enum class ArtifactReifiedValuesEntry { A, B }
private enum class ArtifactReifiedValuesOther { X, Y, Z }
private enum class ArtifactReifiedValuesEmpty

private inline fun <reified T : Enum<T>> artifactReifiedValues(unused: Int = 0): List<T> = enumValues<T>().toList()
private inline fun <reified T : Enum<T>> artifactReifiedNestedValues(): List<T> = artifactReifiedValues<T>()

private class ArtifactReifiedValueFactory {
    companion object {
        inline fun <reified T : Enum<T>> choices(unused: Int = 0): List<T> = enumValues<T>().toList()
    }
}

private fun caseArtifactReifiedEnumValues() {
    println(artifactReifiedValues<ArtifactReifiedValuesEntry>())
    println(artifactReifiedValues<ArtifactReifiedValuesOther>())
    println(artifactReifiedNestedValues<ArtifactReifiedValuesEntry>())
    println(artifactReifiedValues<ArtifactReifiedValuesEmpty>())
    println(artifactReifiedValues<kotlin.annotation.AnnotationRetention>())
    println(ArtifactReifiedValueFactory.choices<ArtifactReifiedValuesEntry>())
    val first = enumValues<ArtifactReifiedValuesEntry>()
    first[0] = ArtifactReifiedValuesEntry.B
    println(artifactReifiedValues<ArtifactReifiedValuesEntry>())
}

private enum class ArtifactReifiedNoinlineEntry { A, B }

private class ArtifactReifiedNoinlineChoice<T>(
    val variants: List<T>,
    val toVariant: (String) -> T,
    val toString: (T) -> String
)

private inline fun <reified T : Enum<T>> ArtifactReifiedNoinlineChoice(
    noinline toVariant: ((String) -> T)? = null,
    noinline toString: (T) -> String = { it.toString().lowercase() }
): ArtifactReifiedNoinlineChoice<T> {
    return ArtifactReifiedNoinlineChoice(
        enumValues<T>().toList(),
        toVariant ?: {
            enumValues<T>().find { e -> toString(e).equals(it, ignoreCase = true) }
                ?: throw IllegalArgumentException("No enum constant $it")
        },
        toString
    )
}

private fun caseArtifactReifiedEnumValuesNoinline() {
    val choice = ArtifactReifiedNoinlineChoice<ArtifactReifiedNoinlineEntry>()
    println(choice.variants)
    println(choice.toVariant("b"))
}

private fun caseEdgeComparableMaxOfMinOfUserDefinedCompareTo() {
    val v1 = EdgeComparableMaxOfMinOfUserDefinedCompareToVersion(1, 2)
    val v2 = EdgeComparableMaxOfMinOfUserDefinedCompareToVersion(1, 5)
    println(maxOf(v1, v2))
    println(minOf(v1, v2))
}

// KUU-3681: A generic interface override must box value-class return values.

@JvmInline
value class X(val x: Any)

interface IFoo<T> {
    fun foo(): T
}

class T2 : IFoo<X> {
    override fun foo(): X = X("O")
}

private fun caseGenericOverrideValueClassReturn() {
    println("[kuu_3681_generic_override_value_class_return]")
    val t: IFoo<X> = T2()
    val r: Any = t.foo()
    println(r is X)
    println((r as X).x)
}

// KUU-3771: an erased-ABI property read (`val i: T`) on a generic value class
// must claim the unboxed payload, not re-tag the payload as the value class —
// the KUU-3670 claim checkcast (kk_op_cast against the erased bound) then
// observes the payload and `IC<T:Int>(42).i` returns 42 instead of throwing
// a spurious ClassCastException (KUU-3409 recurrence).

@JvmInline
value class IC<T: Int>(val i: T)

fun <T: IC<Int>> take(t: T) = t.i

enum class EnumTextE { A; override fun toString(): String = "display" }
fun enumTextExposed(): Enum<*> = EnumTextE.A

var enumTextCalls = 0
enum class EnumTextStateful {
    A { override fun toString(): String { enumTextCalls += 1; return "entry-$enumTextCalls" } },
    B;
    override fun toString(): String { enumTextCalls += 1; return "base-$enumTextCalls" }
}
enum class EnumTextPlain { A }
fun enumTextStateful(): Enum<*> = EnumTextStateful.A
fun enumTextConcrete(): EnumTextStateful = EnumTextStateful.A
fun enumTextRender(value: Enum<*>): String = value.toString()
fun <T : Enum<T>> enumTextImplicit(value: T): String = "$value"
data class Wrapper(val value: Enum<*>)
fun <T> enumTextErasedLambda(f: () -> T) { val value: Any? = f(); println(value) }
inline fun <reified T : Enum<T>> enumTextFactory(): () -> Array<T> = { enumValues<T>() }

fun caseEnumBaseStringification() {
    println(enumTextExposed())
    println(enumTextRender(enumTextExposed()))
    val display: Any = enumTextExposed()
    println(display)
    val value = enumTextStateful()
    println(enumTextCalls)
    println(value)
    println("$value")
    println("prefix:" + value)
    print(value)
    println()
    println(enumTextImplicit(EnumTextStateful.B))
    println(Wrapper(value))
    val nullable: Enum<*>? = value
    println(nullable)
    println("$nullable")
    val absent: Enum<*>? = null
    println(absent)
    println("$absent")
    println(EnumTextPlain.A as Enum<*>)
    enumTextErasedLambda { EnumTextStateful.A }
    val entries = enumTextFactory<EnumTextStateful>()()
    println(enumTextCalls)
    println(entries.toList())
    val function: KFunction<EnumTextStateful> = ::enumTextConcrete
    val reflected = function.call()
    println(enumTextCalls)
    println(reflected as Any)
}

private enum class EnumAnyBoxDirection { NORTH, SOUTH, EAST, WEST }

private fun caseCodegenEnumWidenedToAnyAnswersTypeChecks() {
    val boxed: Any = EnumAnyBoxDirection.WEST
    println(boxed is EnumAnyBoxDirection)
    println(boxed is Enum<*>)
    println(boxed is Comparable<*>)
    println(boxed !is EnumAnyBoxDirection)
    println(boxed as EnumAnyBoxDirection)
    println(boxed as? EnumAnyBoxDirection)
    println(EnumAnyBoxDirection::class.isInstance(boxed))

    val other: Any = 42
    println(other is EnumAnyBoxDirection)
    println(other as? EnumAnyBoxDirection)
    println(EnumAnyBoxDirection::class.isInstance(other))
}

private enum class EnumAnyMixedDirection { NORTH, SOUTH }
private enum class EnumAnyMixedColor { RED, GREEN }

private enum class ArtifactEnumPropertyReferenceEntry { I }

private fun caseArtifactEnumPropertyReferenceGet() {
    val name = (ArtifactEnumPropertyReferenceEntry::name).get(ArtifactEnumPropertyReferenceEntry.I)
    val ordinal = (ArtifactEnumPropertyReferenceEntry::ordinal).get(ArtifactEnumPropertyReferenceEntry.I)
    print("$name:$ordinal")
}

private fun caseCodegenMixedEnumClassesInAnyCollectionFilterCorrectly() {
    val mixed: List<Any> = listOf(EnumAnyMixedDirection.NORTH, EnumAnyMixedColor.RED, EnumAnyMixedDirection.SOUTH, EnumAnyMixedColor.GREEN)
    println(mixed.filterIsInstance<EnumAnyMixedDirection>())
    println(mixed.filterIsInstance<EnumAnyMixedColor>())
    println(mixed.filterIsInstance<Enum<*>>().size)
}

private fun caseGenericValueClassErasedRead() {
    println("[kuu_3771_generic_value_class_erased_read]")
    val ic = IC(42)
    println(ic.i)
    println(IC(7).i)
    val j: Int = ic.i + 1
    println(j)

    // The same claim checkcast applies through the erased-ABI edges that can
    // leave the tagged primitive box in a nominally non-null value-class slot.
    val icn: IC<Int>? = IC(9)
    println(icn?.i)
    println(icn!!.i)
    val icNull: IC<Int>? = null
    println(icNull?.i)
    val a: Any = IC(42)
    println((a as IC<Int>).i)
    println(take(IC(11)))
}

class ReceiverStorageDelegate(private var current: Int) {
    operator fun getValue(thisRef: Any?, property: kotlin.reflect.KProperty<*>): Int = current
    operator fun setValue(thisRef: Any?, property: kotlin.reflect.KProperty<*>, value: Int) { current = value }
}

var receiverStorageTopLevelValue: Int by ReceiverStorageDelegate(1)

object ReceiverStorageSingleton {
    var value: Int by ReceiverStorageDelegate(2)
}

class ReceiverStorageHolder(initial: Int) {
    var value: Int by ReceiverStorageDelegate(initial)
}

private fun caseDelegateHandleReceiverStorage() {
    val first = ReceiverStorageHolder(3)
    val second = ReceiverStorageHolder(4)
    first.value = 5
    second.value = 6
    println(first.value)
    println(second.value)

    receiverStorageTopLevelValue = 7
    println(receiverStorageTopLevelValue)
    ReceiverStorageSingleton.value = 8
    println(ReceiverStorageSingleton.value)

    val firstObject = object {
        var value: Int by ReceiverStorageDelegate(9)
    }
    val secondObject = object {
        var value: Int by ReceiverStorageDelegate(10)
    }
    firstObject.value = 11
    secondObject.value = 12
    println(firstObject.value)
    println(secondObject.value)
}

private fun caseLocalClassDelegatedMapCapture() {
    val m = mapOf("k" to "v")
    class D { val k by m }
    class E { val x = m }
    class F { val k by m; fun direct() = m }

    println(D().k)
    println(E().x)
    println(F().k)
    println(F().direct())
}

private class LocalClassCustomDelegateCaptureValueDelegate<T>(private val stored: T) {
    operator fun getValue(thisRef: Any?, property: KProperty<*>): T = stored
}

private fun localClassCustomDelegateCaptureMakeReader(): () -> String {
    val label = "captured"
    var initialized = 0
    class Box {
        val value by LocalClassCustomDelegateCaptureValueDelegate(label)
        val instance by LocalClassCustomDelegateCaptureValueDelegate(++initialized)
        fun read(): String = "$value:$instance"
    }

    val first = Box()
    val second = Box()
    return { first.read() + "|" + second.read() }
}

private fun caseLocalClassCustomDelegateCapture(): String {
    val read = localClassCustomDelegateCaptureMakeReader()
    return read()
}

private abstract class UnitBridgeA { abstract fun foo(): Any }
private class UnitBridgeB : UnitBridgeA() { override fun foo() {} }

private fun caseGenericOverrideUnitReturn(): Boolean {
    val value: UnitBridgeA = UnitBridgeB()
    return value.foo() === Unit
}

private interface PropertyBridgeHasSize { var size: Int }
private open class PropertyBridgeGeneric<T>(open var size: T)
private class PropertyBridgeIntSize : PropertyBridgeGeneric<Int>(56), PropertyBridgeHasSize

private fun caseGenericOverridePropertyBridge() {
    val value: PropertyBridgeIntSize = PropertyBridgeIntSize()
    val sized: PropertyBridgeHasSize = value
    sized.size = 81
    println(value.size)
    println(sized.size)
}

// KUU-2373: delegated interface member extensions keep dispatch and extension receivers.
fun interface DelegatedMemberProbeBase {
    fun String.print(): String
}
val String.DelegatedMemberProbeFoo: String
    get() = this
class DelegatedMemberProbeDerived(b: DelegatedMemberProbeBase) : DelegatedMemberProbeBase by b
fun DelegatedMemberProbeBox(): String {
    val a = DelegatedMemberProbeDerived(DelegatedMemberProbeBase(String::DelegatedMemberProbeFoo))
    with(a) {
        return "OK".print()
    }
}

fun interface DelegatedMemberProbeMinimal { fun String.print(): String }
class DelegatedMemberProbeMinimalImpl : DelegatedMemberProbeMinimal { override fun String.print() = this }
class DelegatedMemberProbeMinimalDirect : DelegatedMemberProbeMinimal { override fun String.print() = "direct:${this}" }
class DelegatedMemberProbeMinimalDelegate(delegate: DelegatedMemberProbeMinimal) : DelegatedMemberProbeMinimal by delegate

interface DelegatedMemberProbeTypedParent<T> { fun T.decorate(): String }
interface DelegatedMemberProbeMultiPrinter<T> : DelegatedMemberProbeTypedParent<T> {
    fun Any.describe(): String
    fun String.describe(): String
    fun Int.describe(): String
}
class DelegatedMemberProbeMultiPrinterImpl : DelegatedMemberProbeMultiPrinter<String> {
    override fun Any.describe() = "Any:${this}"
    override fun String.describe() = "String:${this}"
    override fun Int.describe() = "Int:${this}"
    override fun String.decorate() = "Inherited:${this}"
}
class DelegatedMemberProbeGenericPrinterDelegate<T>(delegate: DelegatedMemberProbeMultiPrinter<T>) : DelegatedMemberProbeMultiPrinter<T> by delegate

interface DelegatedMemberProbePlain { fun text(): String }
class DelegatedMemberProbePlainImpl : DelegatedMemberProbePlain { override fun text() = "plain" }
class DelegatedMemberProbePlainDelegate(delegate: DelegatedMemberProbePlain) : DelegatedMemberProbePlain by delegate

private fun caseDelegatedInterfaceMemberExtensionReceivers() {
    println(DelegatedMemberProbeBox())
    println(with(DelegatedMemberProbeMinimalDelegate(DelegatedMemberProbeMinimalImpl())) { "OK".print() })
    println(with(DelegatedMemberProbeMinimalImpl()) { "base".print() })
    println(with(DelegatedMemberProbeMinimalDirect()) { "OK".print() })
    println(with(DelegatedMemberProbeGenericPrinterDelegate(DelegatedMemberProbeMultiPrinterImpl())) { "OK".describe() })
    println(with(DelegatedMemberProbeGenericPrinterDelegate(DelegatedMemberProbeMultiPrinterImpl())) { 42.describe() })
    println(with(DelegatedMemberProbeGenericPrinterDelegate(DelegatedMemberProbeMultiPrinterImpl())) { "OK".decorate() })
    println(DelegatedMemberProbePlainDelegate(DelegatedMemberProbePlainImpl()).text())
}

private interface MemberExtensionBridgeExtensionScope<T> { fun <R> R.append(value: T): String }
private class MemberExtensionBridgeStringScope : MemberExtensionBridgeExtensionScope<String> {
    override fun <R> R.append(value: String): String = value
}
private fun MemberExtensionBridgeExtensionScope<String>.result(): String = "O".append("K")

private fun caseGenericMemberExtensionBridge(): String {
    val scope: MemberExtensionBridgeExtensionScope<String> = MemberExtensionBridgeStringScope()
    return scope.result()
}

private open class SuperBridgeA<T> { open fun foo(value: T): T = value }
private open class SuperBridgeB : SuperBridgeA<String>()
private class SuperBridgeC : SuperBridgeB() {
    override fun foo(value: String): String = super.foo(value) + "K"
}

private fun caseGenericOverrideSuperBridge(): String {
    val value: SuperBridgeA<String> = SuperBridgeC()
    return value.foo("O")
}

private interface FakeOverrideBridgeIntTransform { fun transform(value: Int): Int }
private open class FakeOverrideBridgeGenericTransform<T> { open fun transform(value: T): T = value }
private class FakeOverrideBridgeIntTransformImpl : FakeOverrideBridgeGenericTransform<Int>(), FakeOverrideBridgeIntTransform

private fun caseGenericFakeOverrideBridge(): Int {
    val transform: FakeOverrideBridgeIntTransform = FakeOverrideBridgeIntTransformImpl()
    return transform.transform(37)
}

private open class LongOverrideBridgeA<T> { open fun foo(value: T): String = "A" }
private open class LongOverrideBridgeB<T> : LongOverrideBridgeA<T>()
private open class LongOverrideBridgeC : LongOverrideBridgeB<String>() { override fun foo(value: String): String = "C" }
private open class LongOverrideBridgeD : LongOverrideBridgeC()
private class LongOverrideBridgeZ : LongOverrideBridgeD() { override fun foo(value: String): String = "Z" }

private fun caseGenericLongOverrideBridge(): String {
    val value: LongOverrideBridgeA<String> = LongOverrideBridgeZ()
    return value.foo("ignored")
}

private abstract class CovariantBridgeA { abstract fun foo(): Any }
private abstract class CovariantBridgeB : CovariantBridgeA() { abstract override fun foo(): String }
private class CovariantBridgeC : CovariantBridgeB() { override fun foo(): String = "OK" }

private fun caseGenericCovariantAbstractBridge(): Any {
    val value: CovariantBridgeA = CovariantBridgeC()
    return value.foo()
}

private fun caseLazyPublicationKeepsPublishedValue() {
    var count = 0
    val value = lazy(LazyThreadSafetyMode.PUBLICATION) {
        count += 1
        count
    }
    println(value.isInitialized())
    println(value.value)
    println(value.value)
    println(count)
}

private class UserSizePropertyBox {
    val size: Int
        get() = 5
    val isEmpty: Boolean
        get() = false
    fun readSize(): Int = size
    fun readIsEmpty(): Boolean = isEmpty
}
private fun caseImplicitReceiverSizeReadsUserDefinedProperty() {
    val box = UserSizePropertyBox()
    println(box.readSize())
    println(box.size)
    println(box.readIsEmpty())
}

@Suppress("RESERVED_MEMBER_INSIDE_VALUE_CLASS")
@JvmInline
private value class MigratedDiamondValueProbeZ(val data: Int) {
    override fun equals(other: Any?): Boolean =
        other is MigratedDiamondValueProbeZ && data % 256 == other.data % 256
}

private fun caseCustomEqualsWorksWithEqualityOperators() {
    println(MigratedDiamondValueProbeZ(0) != MigratedDiamondValueProbeZ(256))
    println(MigratedDiamondValueProbeZ(0) == MigratedDiamondValueProbeZ(0))
}

open class GenericDelegatedContent { override fun toString() = "OK" }
interface GenericDelegatedBox<E> { fun get(): E }
interface GenericDelegatedContentBox<T : GenericDelegatedContent> : GenericDelegatedBox<T>
object GenericDelegatedContentImpl : GenericDelegatedContentBox<GenericDelegatedContent> { override fun get(): GenericDelegatedContent = GenericDelegatedContent() }
class GenericDelegatedContentUser<T : GenericDelegatedContent> : GenericDelegatedContentBox<T> by (GenericDelegatedContentImpl as GenericDelegatedContentBox<T>)
private fun caseGenericDelegatePreservesReturnDispatch() { println(GenericDelegatedContentUser<GenericDelegatedContent>().get().toString()) }

// KUU-3282: context member extensions retain dispatch, extension, and context receivers through interface dispatch.
class ContextExtensionReceiver(val a: String)
interface ContextExtensionInterface<T> { context(a: ContextExtensionReceiver) fun T.foo(): String }
object ContextExtensionObject : ContextExtensionInterface<ContextExtensionReceiver> { context(a: ContextExtensionReceiver) override fun ContextExtensionReceiver.foo() = a.a }

fun contextExtensionThroughInterface(i: ContextExtensionInterface<ContextExtensionReceiver>): String = with(ContextExtensionReceiver("OK")) {
    with(i) { ContextExtensionReceiver("x").foo() }
}

private fun caseContextMemberExtensionKeepsReceivers() {
    with(ContextExtensionReceiver("OK")) {
        with(ContextExtensionObject as ContextExtensionInterface<ContextExtensionReceiver>) {
            println(ContextExtensionReceiver("x").foo())
        }
    }
    println(contextExtensionThroughInterface(ContextExtensionObject))
}

interface DiamondSpecificityBK { fun foo(): String = "10" }
interface DiamondSpecificityKTrait: DiamondSpecificityBK { override fun foo() = "30" }
class DiamondSpecificityA : DiamondSpecificityBK, DiamondSpecificityKTrait
class DiamondSpecificityReverse : DiamondSpecificityKTrait, DiamondSpecificityBK
interface DiamondSpecificityVia : DiamondSpecificityKTrait
class DiamondSpecificityViaDiamond : DiamondSpecificityBK, DiamondSpecificityVia
interface DiamondSpecificityRoot { fun bar(): String = "root" }
interface DiamondSpecificityLeft : DiamondSpecificityRoot { override fun bar() = "left" }
interface DiamondSpecificityRight : DiamondSpecificityRoot
class DiamondSpecificityCommon : DiamondSpecificityRight, DiamondSpecificityLeft
interface DiamondSpecificityShared { fun same() = "shared" }
interface DiamondSpecificitySharedL : DiamondSpecificityShared
interface DiamondSpecificitySharedR : DiamondSpecificityShared
class DiamondSpecificitySharedDiamond : DiamondSpecificitySharedL, DiamondSpecificitySharedR
interface DiamondSpecificityPropertyParent { val flag: Int get() = 1 }
interface DiamondSpecificityPropertyChild : DiamondSpecificityPropertyParent { override val flag: Int get() = 4 }
class DiamondSpecificityPropertyDiamond : DiamondSpecificityPropertyParent, DiamondSpecificityPropertyChild
var DiamondSpecificityassigned: Int = 0
interface DiamondSpecificityMutableParent {
    var flag: Int
        get() = 1
        set(value) { DiamondSpecificityassigned = value + 1 }
}
interface DiamondSpecificityMutableChild : DiamondSpecificityMutableParent {
    override var flag: Int
        get() = 4
        set(value) { DiamondSpecificityassigned = value + 4 }
}
class DiamondSpecificityMutableDiamond : DiamondSpecificityMutableParent, DiamondSpecificityMutableChild
fun DiamondSpecificitybaseView(value: DiamondSpecificityBK): String = value.foo()
fun DiamondSpecificityrootView(value: DiamondSpecificityRoot): String = value.bar()
fun DiamondSpecificitypropertyView(value: DiamondSpecificityPropertyParent): Int = value.flag
fun DiamondSpecificitymutate(value: DiamondSpecificityMutableParent) {
    println(value.flag)
    value.flag = 3
    println(DiamondSpecificityassigned)
}
private fun caseDiamondOverrideSpecificity() {
    println(DiamondSpecificityA().foo())
    println(DiamondSpecificityReverse().foo())
    println(DiamondSpecificityViaDiamond().foo())
    println(DiamondSpecificityCommon().bar())
    println(DiamondSpecificitySharedDiamond().same())
    println(DiamondSpecificityPropertyDiamond().flag)
    println(DiamondSpecificitybaseView(DiamondSpecificityA()))
    println(DiamondSpecificitybaseView(DiamondSpecificityViaDiamond()))
    println(DiamondSpecificityrootView(DiamondSpecificityCommon()))
    println(DiamondSpecificitypropertyView(DiamondSpecificityPropertyDiamond()))
    DiamondSpecificitymutate(DiamondSpecificityMutableDiamond())
}

interface ArtifactExtensionPropertyBase { var Int.foo: String }
class ArtifactExtensionPropertyImpl : ArtifactExtensionPropertyBase {
    var value: String = "OK"
    override var Int.foo: String
        get() = value
        set(v) { value = v }
}
class ArtifactExtensionPropertyDelegate : ArtifactExtensionPropertyBase by ArtifactExtensionPropertyImpl() {
    fun read(x: Int) = x.foo
    fun write(x: Int, value: String) { x.foo = value }
}
private fun caseArtifactDelegatedExtensionPropertyReadWrite() {
    val d = ArtifactExtensionPropertyDelegate()
    println(d.read(1))
    d.write(1, "updated")
    println(d.read(1))
}

// KUU-2580: member-extension delegates resolve inside a generic apply receiver lambda.
class ArtifactApplyReceiverA { var x: String = "Fail" }

class ArtifactApplyReceiverC {
    var ArtifactApplyReceiverA.y: String by ArtifactApplyReceiverA::x

    fun setAndRead(a: ArtifactApplyReceiverA): String {
        a.y = "OK"
        return a.y
    }
}

fun artifactApplyReceiverBox(): String {
    val a = ArtifactApplyReceiverA()
    ArtifactApplyReceiverC().apply {
        a.y = "OK"
        return a.y
    }
}

private fun caseArtifactMemberExtensionApplyReceiver() {
    println(artifactApplyReceiverBox())
    println(ArtifactApplyReceiverC().setAndRead(ArtifactApplyReceiverA()))
}

@Target(AnnotationTarget.CONSTRUCTOR)
annotation class ConstructorMark(val constructor: String)
@Target(AnnotationTarget.CONSTRUCTOR)
annotation class ComparisonMark(val enabled: Boolean)

open class ConstructorBase(val number: Int)
class AnnotatedSecondary private constructor(val value: Int) {
    @constructor(constructor = "this")
    constructor(): this(7)

    @Deprecated("Use the empty constructor", ReplaceWith("AnnotatedSecondary()"))
    constructor(value: String): this(value.length)
}
class AnnotatedDerived: ConstructorBase {
    @constructor(constructor = "super")
    constructor(): super(9)
}
class AnnotatedComparison {
    @ComparisonMark(1 < 2)
    constructor(number: Int) { check(number == 11) }
}
class AnnotatedAlias {
    @constructor(constructor = "alias")
    constructor(number: Int) { check(number == 13) }
}

@Suppress("DEPRECATION")
private fun caseLLVMAnnotatedSecondaryConstructors() {
    println(AnnotatedSecondary().value)
    println(AnnotatedSecondary("ab").value)
    println(AnnotatedDerived().number)
    AnnotatedComparison(11)
    AnnotatedAlias(13)
}

enum class LLVMEnumCtorStatus(val code: Int) {
    OK(200),
    NOT_FOUND(404)
}

private fun caseLLVMEnumConstructorDelegation() {
    println(LLVMEnumCtorStatus.OK.code)
    println(LLVMEnumCtorStatus.NOT_FOUND.code)
}

class LLVMNestedSingleOuter {
    class Inner {
        fun value(): Int = 7
    }
}

private fun caseLLVMNestedConstructorSingle() {
    println(LLVMNestedSingleOuter.Inner().value())
}

open class LLVMNestedRuntimeP {
    class Q : LLVMNestedRuntimeP()
    object O : LLVMNestedRuntimeP()
}

class LLVMNestedRuntimeWrapper {
    class Item(val v: Int) {
        fun twice() = v * 2
    }
}

sealed class LLVMNestedRuntimeS {
    data class A(val n: Int) : LLVMNestedRuntimeS()
    object B : LLVMNestedRuntimeS()
}

private fun caseLLVMNestedClassRuntimeSemantics() {
    val q = LLVMNestedRuntimeP.Q()
    println(q is LLVMNestedRuntimeP.Q)
    println(q is LLVMNestedRuntimeP)

    val p: LLVMNestedRuntimeP = q
    println(p == LLVMNestedRuntimeP.O)

    val erased: Any = LLVMNestedRuntimeP.Q()
    println(erased is LLVMNestedRuntimeP.Q)

    val s: LLVMNestedRuntimeS = LLVMNestedRuntimeS.A(5)
    println(s is LLVMNestedRuntimeS.A)
    println(when (s) {
        is LLVMNestedRuntimeS.A -> "A${s.n}"
        LLVMNestedRuntimeS.B -> "B"
    })

    println(LLVMNestedRuntimeWrapper.Item(5).twice())
    println(LLVMNestedRuntimeS.A(5))
}

class LLVMNestedPropertiesOuter {
    class Nested(val v: Int)
}

class LLVMNestedPropertiesOuter3 {
    class Nested(var v: Int)
}

class LLVMNestedPropertiesOuter2 {
    class Nested {
        val v: Int = 6
    }
}

class LLVMNestedPropertiesHasInner(val x: Int) {
    inner class Inner(val y: Int) {
        fun sum(): Int = x + y
    }
}

sealed class LLVMNestedPropertiesShape {
    class Cir(val r: Int) : LLVMNestedPropertiesShape()
    class Rect(var w: Int, val h: Int) : LLVMNestedPropertiesShape()
}

fun llvmNestedPropertiesDescribe(shape: LLVMNestedPropertiesShape): String = when (shape) {
    is LLVMNestedPropertiesShape.Cir -> "circle=${shape.r}"
    is LLVMNestedPropertiesShape.Rect -> "rect=${shape.w * shape.h}"
}

private fun caseLLVMNestedConstructorProperties() {
    println("a")
    val n = LLVMNestedPropertiesOuter.Nested(1)
    println("b ${n.v}")

    val mutable = LLVMNestedPropertiesOuter3.Nested(2)
    println(mutable.v)
    mutable.v = 3
    println(mutable.v)
    val other = LLVMNestedPropertiesOuter3.Nested(9)
    println(other.v)
    println(mutable.v)

    println(LLVMNestedPropertiesOuter2.Nested().v)
    println(LLVMNestedPropertiesHasInner(4).Inner(5).sum())
    println(llvmNestedPropertiesDescribe(LLVMNestedPropertiesShape.Cir(5)))
    val rect = LLVMNestedPropertiesShape.Rect(2, 7)
    rect.w = 3
    println(llvmNestedPropertiesDescribe(rect))
}

abstract class LLVMVirtualGetterBase {
    abstract val size: Int
    abstract fun get(index: Int): Int
}

class LLVMVirtualGetterImpl : LLVMVirtualGetterBase() {
    override val size: Int = 3
    override fun get(index: Int): Int = index * 10
}

fun llvmVirtualGetterProbe(b: LLVMVirtualGetterBase): Int {
    var sum = 0
    for (i in 0 until b.size) {
        sum += b.get(i)
    }
    return sum
}

private fun caseLLVMVirtualPropertyGetterArity() {
    println(llvmVirtualGetterProbe(LLVMVirtualGetterImpl()))
}

class LLVMCompanionGetterClass {
    companion object {
        val answer: Int get() = 42
    }

    fun readAnswer() = answer
}

private fun caseLLVMCompanionGetterReceiver() {
    println(LLVMCompanionGetterClass().readAnswer())
}


@JvmInline
private value class ExtraDefaultArgIC(val s: String)

private interface ExtraDefaultArgIFoo<T> {
    fun foo(x: T, s: String = "K"): String
}

private class ExtraDefaultArgFooImpl : ExtraDefaultArgIFoo<ExtraDefaultArgIC> {
    override fun foo(x: ExtraDefaultArgIC, s: String): String = x.s + s
}

var secondaryScalarCalls = 0

@JvmInline value class SecondaryScalarV(val x: Int) {
    constructor(s: String) : this(s.length) { secondaryScalarCalls += 1 }
}

@JvmInline value class SecondaryScalarIC private constructor(val i: Int) {
    constructor() : this(0) {}
}

@JvmInline value class SecondaryScalarW(val x: Int) {
    constructor(a: Int, b: Int) : this(a + b)
    constructor(a: Long, b: Int) : this(a.toInt(), b)
}

private fun caseValueClassSecondaryConstructorResults() {
    // SecondaryScalarW exercises secondaries with more than one parameter, both
    // called directly and through secondary-to-secondary delegation.
    val matches = SecondaryScalarV("abc").x == 3 && secondaryScalarCalls == 1 && SecondaryScalarIC().i == 0 &&
        SecondaryScalarW(1, 2).x == 3 && SecondaryScalarW(2L, 3).x == 5
    // Divide by zero only when a value or constructor side effect is wrong.
    val divisor = if (matches) 1 else 0
    val probe = 1 / divisor
}

@JvmInline value class SecondaryCollectionIC<T>(val value: List<T>) {
    constructor(value: T) : this(listOf(value))
}

@JvmInline value class SecondaryCollectionSC(val value: List<String>) {
    constructor(value: String) : this(listOf(value, value + "!"))
}

@JvmInline value class SecondaryCollectionIA(val value: IntArray) {
    constructor(value: Int) : this(intArrayOf(value, value + 1))
}

private fun caseValueClassSecondaryConstructorCollectionResults() {
    val matches = SecondaryCollectionIC("abc").value.singleOrNull() == "abc" &&
        SecondaryCollectionIC(listOf("x", "y")).value.size == 2 &&
        SecondaryCollectionSC("s").value == listOf("s", "s!") &&
        SecondaryCollectionIA(5).value.toList() == listOf(5, 6)
    // Divide by zero only when a delegated value comes back wrong.
    val divisor = if (matches) 1 else 0
    val probe = 1 / divisor
}

private fun caseMigratedGenericValueClassDefaultArguments() {
    val concrete = ExtraDefaultArgFooImpl()
    val generic: ExtraDefaultArgIFoo<ExtraDefaultArgIC> = concrete
    println(concrete.foo(ExtraDefaultArgIC("O")))
    println(generic.foo(ExtraDefaultArgIC("O")))
    println(concrete.foo(ExtraDefaultArgIC("O"), "!"))
    println(generic.foo(ExtraDefaultArgIC("O"), "!"))
}


@JvmInline private value class ExtraDefaultArgNumberValue(val value: Int)
@JvmInline private value class ExtraDefaultArgDoubleValue(val value: Double)
@JvmInline private value class ExtraDefaultArgMaybeValue(val value: String?)
private class ExtraDefaultArgPayload(val text: String)
@JvmInline private value class ExtraDefaultArgRefValue(val value: ExtraDefaultArgPayload)
@JvmInline private value class ExtraDefaultArgGenericText<T : String>(val value: T)

private interface ExtraDefaultArgNumberService<T> { fun number(value: T, suffix: String = "!"): String }
private class ExtraDefaultArgNumberImpl : ExtraDefaultArgNumberService<ExtraDefaultArgNumberValue> {
    override fun number(value: ExtraDefaultArgNumberValue, suffix: String): String = value.value.toString() + suffix
}
private interface ExtraDefaultArgDoubleService<T> { fun double(value: T, suffix: String = "!"): String }
private class ExtraDefaultArgDoubleImpl : ExtraDefaultArgDoubleService<ExtraDefaultArgDoubleValue> {
    override fun double(value: ExtraDefaultArgDoubleValue, suffix: String): String = value.value.toString() + suffix
}
private interface ExtraDefaultArgMaybeService<T> { fun maybe(value: T, suffix: String = "!"): String }
private class ExtraDefaultArgMaybeImpl : ExtraDefaultArgMaybeService<ExtraDefaultArgMaybeValue> {
    override fun maybe(value: ExtraDefaultArgMaybeValue, suffix: String): String = (value.value ?: "null") + suffix
}
private interface ExtraDefaultArgRefService<T> { fun reference(value: T, suffix: String = "!"): String }
private class ExtraDefaultArgRefImpl : ExtraDefaultArgRefService<ExtraDefaultArgRefValue> {
    override fun reference(value: ExtraDefaultArgRefValue, suffix: String): String = value.value.text + suffix
}
private interface ExtraDefaultArgStringService<T> { fun text(value: T, suffix: String = "!"): String }
private class ExtraDefaultArgStringImpl : ExtraDefaultArgStringService<String> {
    override fun text(value: String, suffix: String): String = value + suffix
}
private interface ExtraDefaultArgGenericService<T> { fun generic(value: T, suffix: String = "!"): String }
private class ExtraDefaultArgGenericImpl : ExtraDefaultArgGenericService<ExtraDefaultArgGenericText<String>> {
    override fun generic(value: ExtraDefaultArgGenericText<String>, suffix: String): String = value.value + suffix
}
private fun caseMigratedGenericValueClassDefaultArgumentBackings() {
    val number: ExtraDefaultArgNumberService<ExtraDefaultArgNumberValue> = ExtraDefaultArgNumberImpl()
    println(ExtraDefaultArgNumberImpl().number(ExtraDefaultArgNumberValue(42)))
    println(number.number(ExtraDefaultArgNumberValue(42)))
    val double: ExtraDefaultArgDoubleService<ExtraDefaultArgDoubleValue> = ExtraDefaultArgDoubleImpl()
    println(ExtraDefaultArgDoubleImpl().double(ExtraDefaultArgDoubleValue(-0.0)))
    println(double.double(ExtraDefaultArgDoubleValue(-0.0)))
    val maybe: ExtraDefaultArgMaybeService<ExtraDefaultArgMaybeValue> = ExtraDefaultArgMaybeImpl()
    println(ExtraDefaultArgMaybeImpl().maybe(ExtraDefaultArgMaybeValue(null)))
    println(maybe.maybe(ExtraDefaultArgMaybeValue("X")))
    val reference: ExtraDefaultArgRefService<ExtraDefaultArgRefValue> = ExtraDefaultArgRefImpl()
    println(ExtraDefaultArgRefImpl().reference(ExtraDefaultArgRefValue(ExtraDefaultArgPayload("R"))))
    println(reference.reference(ExtraDefaultArgRefValue(ExtraDefaultArgPayload("R"))))
    val string: ExtraDefaultArgStringService<String> = ExtraDefaultArgStringImpl()
    println(ExtraDefaultArgStringImpl().text("S"))
    println(string.text("S"))
    val generic: ExtraDefaultArgGenericService<ExtraDefaultArgGenericText<String>> = ExtraDefaultArgGenericImpl()
    println(ExtraDefaultArgGenericImpl().generic(ExtraDefaultArgGenericText("G")))
    println(generic.generic(ExtraDefaultArgGenericText("G")))
}

// KUU-1588: anonymous object expressions must support interface delegation.
interface SimpleObjectDelegateGreeter { fun greet(): String }
class SimpleObjectDelegateImpl : SimpleObjectDelegateGreeter { override fun greet() = "hi" }

private fun caseSimpleAnonymousObjectDelegation() {
    val o = object : SimpleObjectDelegateGreeter by SimpleObjectDelegateImpl() {}
    println(o.greet())
}

open class Base {
    final override fun toString(): String = "OK"
    final override fun hashCode(): Int = 42
    final override fun equals(other: Any?): Boolean = false
}
data class DataClass(val field: String) : Base()

abstract class Root {
    final override fun toString(): String = "ROOT"
}
abstract class Mid : Root()
data class DeepChild(val field: String) : Mid()

open class OpenBase {
    override fun toString(): String = "open-base"
}
data class OpenChild(val field: String) : OpenBase()

class Plain : Base()

private fun caseInheritedToStringVirtualCall() {
    val d = DataClass("x")
    println(d.toString())
    println(d.hashCode())
    println(d.equals(d))
    println(DeepChild("x").toString())
    println(OpenChild("x").toString())
    println(Plain().toString())
}

object K : Code("K")
open class Code(val x: String) { override fun toString() = x }
class O { companion object: Code("O") }
class Sub(val y: String) : Code(y)
fun inheritedVtableBox() = O.toString() + K.toString()
private fun caseInheritedToStringVtableSlot() {
    println(inheritedVtableBox())
    println(K.toString())
    println(Sub("S").toString())
    println(Code("C").toString())
    val c: Code = Sub("P")
    println(c.toString())
}

private class ErasedThrowingEquality(val failure: IllegalStateException) {
    var calls = 0
    override fun equals(other: Any?): Boolean {
        calls++
        throw failure
    }
    override fun hashCode(): Int = 0
}

private fun <T> erasedGenericEqual(a: T, b: T): Boolean = a == b
private fun <T> erasedGenericUnequal(a: T, b: T): Boolean = a != b
private fun erasedAnyEqual(a: Any?, b: Any?): Boolean = a == b
private fun erasedAnyUnequal(a: Any?, b: Any?): Boolean = a != b

private fun explicitAnyEquals(a: Any, b: Any?): Boolean = a.equals(b)
private fun <T : Any> explicitGenericEquals(a: T, b: Any?): Boolean = a.equals(b)
private fun explicitSafeEquals(a: Any?, b: Any?): Boolean? = a?.equals(b)
private fun explicitIntPeer(a: Any): Boolean = a.equals(0)
private fun explicitDoublePeer(a: Any): Boolean = a.equals(-0.0)

private fun caseErasedStructuralEqualityThrows() {
    val failure = IllegalStateException("original equals")
    val a = ErasedThrowingEquality(failure)
    val b = ErasedThrowingEquality(failure)
    try { println(erasedGenericEqual(a, b)) }
    catch (caught: IllegalStateException) { println("generic-eq:${caught === failure}:${a.calls}") }
    try { println(erasedGenericUnequal(a, b)) }
    catch (caught: IllegalStateException) { println("generic-ne:${caught === failure}:${a.calls}") }
    try { println(erasedAnyEqual(a, b)) }
    catch (caught: IllegalStateException) { println("erased-eq:${caught === failure}:${a.calls}") }
    try { println(erasedAnyUnequal(a, b)) }
    catch (caught: IllegalStateException) { println("erased-ne:${caught === failure}:${a.calls}") }
    try { println(erasedAnyEqual(a, a)) }
    catch (caught: IllegalStateException) { println("same-object:${caught === failure}:${a.calls}") }
    try { println(erasedAnyEqual(a, null)) }
    catch (caught: IllegalStateException) { println("variable-null:${caught === failure}:${a.calls}") }
    val erasedA: Any? = a
    val erasedB: Any? = b
    try { println(erasedA == erasedB) }
    catch (caught: IllegalStateException) { println("local-eq:${caught === failure}:${a.calls}") }
    try { println(erasedA != erasedB) }
    catch (caught: IllegalStateException) { println("local-ne:${caught === failure}:${a.calls}") }
    println(erasedA == null)
    println(erasedA === erasedB)
    println(erasedAnyEqual(null, a))
    println(erasedAnyEqual(null, null))
    println(erasedGenericEqual("a", "a"))
    println(erasedGenericUnequal("a", "a"))
    println(erasedAnyUnequal(1, 2))
    try { println(explicitAnyEquals(a, b)) }
    catch (caught: IllegalStateException) { println("explicit:${caught === failure}:${a.calls}") }
    try { println(explicitGenericEquals(a, a)) }
    catch (caught: IllegalStateException) { println("explicit-generic-self:${caught === failure}:${a.calls}") }
    try { println(explicitSafeEquals(a, null)) }
    catch (caught: IllegalStateException) { println("explicit-safe-null:${caught === failure}:${a.calls}") }
    try { println(a.equals(b)) }
    catch (caught: IllegalStateException) { println("explicit-concrete:${caught === failure}:${a.calls}") }
    println(explicitSafeEquals(null, a))
    println(explicitAnyEquals(1, 1L))
    println(explicitAnyEquals(1L, 1))
    println(explicitAnyEquals(0, false))
    println(explicitAnyEquals(-0.0, 0.0))
    println(explicitAnyEquals(-0.0f, 0.0f))
    println(explicitAnyEquals(Double.NaN, Double.NaN))
    println(explicitAnyEquals(Float.NaN, Float.NaN))
    println(explicitIntPeer(0))
    println(explicitIntPeer(false))
    println(explicitDoublePeer(-0.0))
    println(explicitDoublePeer(0.0))
    println(b.calls)
}

private class StringClassDelegate(base: KClass<String>) : KClass<String> by base

private fun takeStringClass(value: KClass<String>) = "taken"

private fun caseDelegatedKClassArgument() {
    println(takeStringClass(StringClassDelegate(String::class)))
    val k: KClass<String> = StringClassDelegate(String::class)
    println(takeStringClass(k))
}

fun main() {
    println("[delegated_kclass_argument]")
    caseDelegatedKClassArgument()
    println("[erased_structural_equality_throws]")
    caseErasedStructuralEqualityThrows()
    println("[inherited_to_string_virtual_call]")
    caseInheritedToStringVirtualCall()
    println("[inherited_to_string_vtable_slot]")
    caseInheritedToStringVtableSlot()
    println("[simple_anonymous_object_delegation]")
    caseSimpleAnonymousObjectDelegation()
    println("[value_class_generic_interface_default_arg]")
    caseMigratedGenericValueClassDefaultArguments()
    println("[value_class_generic_interface_default_arg_backings]")
    caseMigratedGenericValueClassDefaultArgumentBackings()
    caseValueClassSecondaryConstructorResults()
    println("[caseValueClassSecondaryConstructorResults] OK")
    caseValueClassSecondaryConstructorCollectionResults()
    println("[caseValueClassSecondaryConstructorCollectionResults] OK")
    println("[llvm_annotated_secondary_constructors]")
    caseLLVMAnnotatedSecondaryConstructors()
    println("[llvm_enum_constructor_delegation]")
    caseLLVMEnumConstructorDelegation()
    println("[llvm_nested_constructor_single]")
    caseLLVMNestedConstructorSingle()
    println("[llvm_nested_class_runtime_semantics]")
    caseLLVMNestedClassRuntimeSemantics()
    println("[llvm_nested_constructor_properties]")
    caseLLVMNestedConstructorProperties()
    println("[llvm_virtual_property_getter_arity]")
    caseLLVMVirtualPropertyGetterArity()
    println("[llvm_companion_getter_receiver]")
    caseLLVMCompanionGetterReceiver()

    println("[artifact_member_extension_apply_receiver]")
    caseArtifactMemberExtensionApplyReceiver()

    println("[artifact_delegated_extension_property_read_write]")
    caseArtifactDelegatedExtensionPropertyReadWrite()

    println("[callable_references_in_conditional_lazy_delegates]")
    caseCallableReferencesInConditionalLazyDelegates()
    println("[local_custom_delegate_returns_string]")
    caseLocalCustomDelegateReturnsString()
    println("[local_custom_delegate_returns_unboxed_int]")
    caseLocalCustomDelegateReturnsUnboxedInt()
    println("[trailing_lambda_delegates_across_property_scopes]")
    caseTrailingLambdaDelegatesAcrossPropertyScopes()
    println("[diamond_override_specificity]")
    caseDiamondOverrideSpecificity()
    println("[lazy_publication_keeps_published_value]")
    caseLazyPublicationKeepsPublishedValue()
    println("[implicit_receiver_size_reads_user_property]")
    caseImplicitReceiverSizeReadsUserDefinedProperty()
    println("[object_literal_super_ctor_overload]")
    caseObjectLiteralSuperCtorOverload()
    println("[value_class_custom_equals_operator]")
    caseCustomEqualsWorksWithEqualityOperators()
    println("[object_literal_lambda_super_ctor_capture]")
    caseObjectLiteralLambdaSuperCtorCapture()
    println("[empty_object_literal_no_ctor_args]")
    caseEmptyObjectLiteralNoCtorArgs()
    println("[empty_object_literal_lambda_capture]")
    caseEmptyObjectLiteralLambdaCapture()
    println("[bundled_member_field_compound]")
    caseBundledMemberFieldCompoundAssignConvertsPrimitiveAndClassRHS()
    println("[empty_object_literal_supertype_registration]")
    caseEmptyObjectLiteralSupertypeRegistration()
    println("[delegate_handle_receiver_storage]")
    caseDelegateHandleReceiverStorage()
    println("[map_view_iteration_uses_runtime_links]")
    caseMapViewIterationUsesRuntimeLinks()
    println("[hash_map_properties_do_not_use_nominal_vtable]")
    caseHashMapPropertiesDoNotUseNominalVtable()
    println("[filter_is_instance_on_collection_and_set_receivers_links]")
    caseFilterIsInstanceOnCollectionAndSetReceiversLinks()
    println("[hash_map_subclass_object_literal_indexed_assignment]")
    caseHashMapSubclassObjectLiteralIndexedAssignment()
    println("[linked_hash_map_properties_preserve_insertion_order]")
    caseLinkedHashMapPropertiesPreserveInsertionOrder()
    println("[portable_open_class_virtual_dispatch]")
    casePortableOpenClassVirtualDispatchRuntime()
    println("[nested_generic_return_dispatch]")
    caseNestedGenericReturnDispatch()
    println("[interface_block_body_dispatch]")
    caseInterfaceBlockBodyDispatch()
    println("[portable_open_class_to_string_vtable_abi]")
    casePortableOpenClassToStringVtableABI()
    println("[portable_inherited_interface_itable_dispatch]")
    casePortableInheritedInterfaceItableDispatchRuntime()
    println("[portable_unqualified_self_call_dispatch]")
    casePortableUnqualifiedSelfCallDispatchRuntime()
    println("[map_destructuring_unboxes_primitive_values]")
    caseMapDestructuringUnboxesPrimitiveValues()
    caseDataClassFloatingEquality()
    caseDataClassScalarEquality()
    println("[object_override_is_used_by_print_and_println]")
    caseObjectOverrideIsUsedByPrintAndPrintln()
    caseDataClassComponentAndOverflowHash()
    caseInnerReadsItsOwnOuter()
    println("[portable_object_literal_semicolon_body]")
    casePortableObjectLiteralSemicolonBody()
    println("[portable_object_literal_nested_semicolons]")
    casePortableObjectLiteralNestedSemicolons()
    println("[portable_object_literal_getter_sibling_inherited]")
    casePortableObjectLiteralGetterSiblingInherited()
    println("[portable_object_literal_custom_setter]")
    casePortableObjectLiteralCustomSetter()
    println("[portable_object_literal_accessor_capture]")
    casePortableObjectLiteralAccessorCapture()
    println("[named_object_implicit_setter_and_lazy_delegate_access]")
    caseNamedObjectImplicitSetterAndLazyDelegateAccess()
    println("[object_literal_captures_primary_constructor_property]")
    caseObjectLiteralCapturesPrimaryConstructorProperty()
    println("[interface_override_inherits_base_default_argument]")
    caseInterfaceOverrideInheritsBaseDefaultArgument()
    println("[nullable_enum_name_ordinal]")
    caseNullableEnumNameOrdinal()
    println("[nullable_enum_methods]")
    caseNullableEnumMethods()
    println("[nullable_enum_unwrap_boundaries]")
    caseNullableEnumUnwrapBoundaries()
    println("[class_override_inherits_base_default_argument]")
    caseClassOverrideInheritsBaseDefaultArgument()
    println("[edge_lazy_of_value_read]")
    caseEdgeLazyOfValueRead()
    println("[edge_lazy_block_value_read]")
    caseEdgeLazyBlockValueRead()
    println("[edge_direct_lazy_call_value_read]")
    caseEdgeDirectLazyCallValueRead()
    println("[edge_lazy_block_capturing_outer_variable]")
    caseEdgeLazyBlockCapturingOuterVariable()
    println("[edge_explicitly_typed_lazy_of_value_read]")
    caseEdgeExplicitlyTypedLazyOfValueRead()
    println("[edge_object_literal_lazy_delegate_both_receivers]")
    caseEdgeObjectLiteralLazyDelegateBothReceivers()
    println("[edge_object_literal_lazy_delegate_captures_outer_local]")
    caseEdgeObjectLiteralLazyDelegateCapturesOuterLocal()
    println("[migrated_top_level_extension_receiver_delegate]")
    case_migrated_top_level_extension_receiver_delegate()
    println("[migrated_late_extension_receiver_delegate]")
    case_migrated_late_extension_receiver_delegate()
    println("[migrated_delegated_property_reference_bound_cast_receivers]")
    case_migrated_delegated_property_reference_bound_cast_receivers()
    println("[migrated_member_extension_receiver_property_delegate]")
    case_migrated_member_extension_receiver_property_delegate()
    println("[migrated_constant_property_reference_delegate]")
    case_migrated_constant_property_reference_delegate()
    println("[migrated_companion_open_bound_property_delegates]")
    case_migrated_companion_open_bound_property_delegates()
    println("[migrated_member_extension_receiver_delegate]")
    case_migrated_member_extension_receiver_delegate()
    println("[edge_local_delegate_boolean]")
    caseEdgeLocalDelegateBoolean()
    println("[edge_member_lazy_delegate_captures_label]")
    caseEdgeMemberLazyDelegateCapturesLabel()
    println("[edge_member_lazy_delegate_uses_typed_instance_state]")
    caseEdgeMemberLazyDelegateUsesTypedInstanceState()
    println("[edge_member_lazy_delegate_per_instance_storage]")
    caseEdgeMemberLazyDelegatePerInstanceStorage()
    println("[same_named_extension_delegates_separate_storage]")
    caseSameNamedExtensionDelegatesSeparateStorage()
    println() // Delimit the original print-only observation.
    println("[delegated_extension_property_reference_delegate]")
    caseDelegatedExtensionPropertyReferenceDelegate()
    println() // Delimit the original print-only observation.
    println("[member_extension_delegate_mutable_property_reference]")
    caseMemberExtensionDelegateMutablePropertyRef()
    println("[delegated_interface_member_extension_receivers]")
    caseDelegatedInterfaceMemberExtensionReceivers()
    println() // Delimit the original print-only observation.
    println("[edge_local_provide_delegate_string]")
    caseEdgeLocalProvideDelegateString()
    println("[edge_local_provide_delegate_var_set_value]")
    caseEdgeLocalProvideDelegateVarSetValue()
    println("[edge_top_level_provide_delegate_still_works]")
    caseEdgeTopLevelProvideDelegateStillWorks()
    println("[edge_member_provide_delegate_resolved_operator]")
    caseEdgeMemberProvideDelegateResolvedOperator()
    println("[edge_member_delegate_int_still_works]")
    caseEdgeMemberDelegateIntStillWorks()
    println("[edge_member_observable_delegate]")
    caseEdgeMemberObservableDelegate()
    println("[edge_member_observable_delegate_int_values]")
    caseEdgeMemberObservableDelegateIntValues()
    println("[edge_member_vetoable_delegate]")
    caseEdgeMemberVetoableDelegate()
    println("[edge_member_delegate_callback_capture]")
    caseEdgeMemberDelegateCallbackCapture()
    println("[edge_member_not_null_delegate]")
    caseEdgeMemberNotNullDelegate()
    println("[edge_top_level_stdlib_delegates]")
    caseEdgeTopLevelStdlibDelegates()
    println("[edge_object_literal_custom_delegate_read_write_compound]")
    caseEdgeObjectLiteralCustomDelegateReadWriteCompound()
    println("[edge_comparison_operators_user_defined_compare_to_through_generic_bound]")
    caseEdgeComparisonOperatorsUserDefinedCompareToThroughGenericBound()
    println("[edge_comparison_operators_compare_to_across_related_runtime_types]")
    caseEdgeComparisonOperatorsCompareToAcrossRelatedRuntimeTypes()
    println("[edge_comparison_operators_compare_to_interface_default_swapped_declaration_order]")
    caseEdgeComparisonOperatorsCompareToInterfaceDefaultSwappedDeclarationOrder()
    println("[edge_comparable_max_of_min_of_user_defined_compare_to]")
    caseEdgeComparableMaxOfMinOfUserDefinedCompareTo()
    println("[artifact_reified_enum_values]")
    caseArtifactReifiedEnumValues()
    println("[artifact_reified_enum_values_noinline]")
    caseArtifactReifiedEnumValuesNoinline()

    caseGenericOverrideValueClassReturn()
    println("[codegen_enum_widened_to_any_answers_type_checks]")
    caseCodegenEnumWidenedToAnyAnswersTypeChecks()
    println("[codegen_mixed_enum_classes_in_any_collection_filter_correctly]")
    caseCodegenMixedEnumClassesInAnyCollectionFilterCorrectly()
    print("[enum_property_reference_get] ")
    caseArtifactEnumPropertyReferenceGet()
    println() // Delimit the original no-newline result from the following case.
    caseGenericValueClassErasedRead()
    println("[kuu_2914_virtual_call_during_super_init]")
    case_codegen_kuu_2914_virtual_call_during_super_init()
    println("[migrated_sam_lambda_object_delegation]")
    case_migrated_sam_lambda_object_delegation()
    println("[migrated_object_interface_delegation_property_initializers]")
    case_migrated_object_interface_delegation_property_initializers()
    println("[inherited_bound_delegation_dispatch]")
    caseInheritedBoundDelegationDispatch()
    println("[object_literal_member_nested_interface_delegation] ${case_codegen_object_literal_member_nested_interface_delegation()}")
    println("[kt11634_4] ${case_codegen_kt11634_4()}")
    println("[anonymous_object_interface_delegation_members]")
    case_codegen_anonymous_object_interface_delegation_members()
    println("[migrated_object_literal_override_dispatches_through_base_typed_static_type]")
    caseMigratedObjectLiteralOverrideDispatchesThroughBaseTypedStaticType()
    println("[object_literal_multiline_after_equals]")
    caseObjectLiteralMultilineAfterEquals()
    println("[object_literal_bare_lambda_override]")
    caseObjectLiteralBareLambdaOverride()
    println("[object_literal_empty_body_constructor_args]")
    caseObjectLiteralEmptyBodyConstructorArgs()
    println("[object_literal_apply_outer_capture]")
    caseObjectLiteralApplyOuterCapture()
    println("[migrated_object_literal_runs_superclass_constructor_with_arguments]")
    caseMigratedObjectLiteralRunsSuperclassConstructorWithArguments()
    println("[migrated_object_literal_superclass_constructor_argument_resolves_generic_outer_parameter]")
    caseMigratedObjectLiteralSuperclassConstructorArgumentResolvesGenericOuterParameter()
    println("[kuu_2876_inherited_class_property_itable]")
    case_codegen_kuu_2876_inherited_class_property_itable()
    println("[interface_stored_property_dispatch]")
    case_codegen_interface_stored_property_dispatch()
    println("[object_expression_stored_property_read_through_interface]")
    caseObjectExpressionStoredPropertyReadThroughInterface()
    println("[named_class_stored_property_read_through_interface]")
    caseNamedClassStoredPropertyReadThroughInterface()
    println("[interface_typed_parameter_property_read]")
    caseInterfaceTypedParameterPropertyRead()
    println("[custom_getter_property_read_through_interface]")
    caseCustomGetterPropertyReadThroughInterface()
    println("[implicit_receiver_property_read_inside_interface_default_method]")
    caseImplicitReceiverPropertyReadInsideInterfaceDefaultMethod()
    println("[kuu_2090_generic_interface_property_setter]")
    case_codegen_kuu_2090_generic_interface_property_setter()
    println("[bug223_int_property_boxing]")
    caseBug223IntPropertyBoxing()
    println("[bug223_abstract_property_inside_base_method]")
    caseBug223AbstractPropertyInsideBaseMethod()
    println("[bug223_direct_receiver_read]")
    caseBug223DirectReceiverRead()
    println("[bug223_class_property_virtual_dispatch]")
    caseBug223ClassPropertyVirtualDispatch()
    println("[interface_member_extension_property] ${caseInterfaceMemberExtensionProperty()}")
    println("[member_extension_property_receivers]")
    caseMemberExtensionPropertyReceivers()
    println("[class_delegation] ${caseClassDelegation()}")
    println("[local_data_class_captured_methods]")
    caseLocalDataClassCapturedMethods()
    println("[local_class_private_setter_reference]")
    caseLocalClassPrivateSetterReference()
    println("[local_class_capture] ${caseLocalClassCapture()}")
    println("[println_nullable_class_null_receiver_prints_null]")
    casePrintlnNullableClassNullReceiverPrintsNull()
    println("[println_nullable_class_non_null_receiver_calls_to_string]")
    casePrintlnNullableClassNonNullReceiverCallsToString()
    println("[println_nullable_data_class_null_receiver_prints_null]")
    casePrintlnNullableDataClassNullReceiverPrintsNull()
    println("[println_nullable_data_class_non_null_receiver_uses_generated_to_string]")
    casePrintlnNullableDataClassNonNullReceiverUsesGeneratedToString()
    println("[local_subclass_inherited_capture] ${caseLocalSubclassInheritedCapture()}")
    println("[hash_set_superclass_constructors]")
    caseHashSetSuperclassConstructors()
    println("[local_inherited_capture_matrix]")
    caseLocalInheritedCaptureMatrix()
    println("[kuu_2960_shared_capture_cells]")
    caseKuu2960SharedCaptureCells()
    println("[kuu_2960_inline_inner_outer]")
    caseKuu2960InlineInnerOuter()
    println("[kuu_2960_generic_inner_outer]")
    println("[kuu_3812_generic_kfunction_return_type]")
    caseGenericKFunctionReturnType()
    println("[vararg_property_uses_stable_entry_storage]")
    caseVarargPropertyUsesStableEntryStorage()
    println("[defaults_beyond_the_call_a_b_i_mask_remain_evaluated]")
    caseDefaultsBeyondTheCallABIMaskRemainEvaluated()
    println("[enum_base_stringification]")
    caseEnumBaseStringification()
    println("[parameter_plan_supports_wide_named_defaults_and_earlier_references]")
    caseParameterPlanSupportsWideNamedDefaultsAndEarlierReferences()
    println("[secondary_constructor_only_enum_retains_body_initialization]")
    caseSecondaryConstructorOnlyEnumRetainsBodyInitialization()
    println("[kuu_3404_companion_constructor_argument_init_order]")
    caseCompanionConstructorArgumentInitializationOrder()
    caseKuu2960GenericInnerOuter()
    println("[local_class_delegated_map_capture]")
    caseLocalClassDelegatedMapCapture()
    println("[local_class_custom_delegate_capture] ${caseLocalClassCustomDelegateCapture()}")
    println("[generic_override_unit_return] ${caseGenericOverrideUnitReturn()}")
    println("[generic_override_property_bridge]")
    caseGenericOverridePropertyBridge()
    println("[generic_member_extension_bridge] ${caseGenericMemberExtensionBridge()}")
    println("[generic_override_super_bridge] ${caseGenericOverrideSuperBridge()}")
    println("[generic_fake_override_bridge] ${caseGenericFakeOverrideBridge()}")
    println("[generic_long_override_bridge] ${caseGenericLongOverrideBridge()}")
    println("[generic_covariant_abstract_bridge] ${caseGenericCovariantAbstractBridge()}")
    println("[constructor_arguments_are_evaluated_once]")
    caseConstructorArgumentsAreEvaluatedOnce()
    println("[default_constructor_expressions_are_evaluated_once]")
    caseDefaultConstructorExpressionsAreEvaluatedOnce()
    println("[primary_constructor_var_writes_use_entry_storage]")
    casePrimaryConstructorVarWritesUseEntryStorage()
    println("[secondary_constructor_selection_and_bodies]")
    caseSecondaryConstructorSelectionAndBodies()
    println("[secondary_constructor_unit_return]")
    caseSecondaryConstructorUnitReturn()
    println("[named_arguments_and_defaults_referring_to_earlier_parameters]")
    caseNamedArgumentsAndDefaultsReferringToEarlierParameters()
    println("[local_function_default_parameter_dependency]")
    caseLocalFunctionEarlierArgumentDefault()
    println("[local_function_default_class_generic_char]")
    caseLocalFunctionGenericReceiverDefault()
    println("[init_blocks_run_on_first_access]")
    caseInitBlocksRunOnFirstAccess()
    println("[body_properties_are_stored_per_entry]")
    caseBodyPropertiesAreStoredPerEntry()
    println("[entry_body_override_val]")
    caseEntryBodyOverrideVal()
    println("[entry_body_stored_properties_are_readable_from_overrides]")
    caseEntryBodyStoredPropertiesAreReadableFromOverrides()
    println("[interface_property_overridden_by_constructor_property_through_interface]")
    caseInterfacePropertyOverriddenByConstructorPropertyThroughInterface()
    println("[enum_companion_class_name]")
    case_enum_companion_class_name()
    println("[generic_enum_base_properties]")
    caseGenericEnumBaseProperties()
    println("[enum_companion_and_synthetic_members]")
    case_enum_companion_and_synthetic_members()
    println("[concrete_enum_name_and_ordinal]")
    case_concrete_enum_name_and_ordinal()
    println("[builtin_enum_ordinal_through_interface]")
    case_builtin_enum_ordinal_through_interface()
    println("[enum_interface_dispatch_collections_vararg]")
    case_enum_interface_dispatch_collections_vararg()
    println("[bug225_statically_typed_enum_checks]")
    caseBug225StaticallyTypedEnumChecks()
    println("[generic_delegate_return_dispatch]")
    caseGenericDelegatePreservesReturnDispatch()
    println("[context_member_extension_interface_dispatch]")
    caseContextMemberExtensionKeepsReceivers()
    println("[fixture_inherited_nested_fallback]")
    caseFixtureInheritedNestedFallback()
    println("[fixture_static_class_initializer]")
    caseFixtureStaticClassInitializer()
    println("[fixture_inline_qualified_super]")
    caseFixtureInlineQualifiedSuper()
    println("[kuu2144_local_class_primitive_vararg_property]")
    case_kuu2144_local_class_primitive_vararg_property()
}

data class LoweredDouble(val value: Double)
data class LoweredFloat(val value: Float)
data class LoweredNullableDouble(val value: Double?)
data class LoweredNullableFloat(val value: Float?)
data class LoweredNullableScalars(val i: Int?, val l: Long?, val b: Boolean?)
data class LoweredMixedScalars(val i: Int, val l: Long, val d: Double, val nullable: Double?)
data class LoweredHash(val x: Int, val y: Int)

private fun caseDataClassFloatingEquality() {
    val otherDoubleNaN = Double.fromBits(0x7ff8000000000001L)
    val otherFloatNaN = Float.fromBits(0x7fc00001)
    println("[data_class_double_equality] " +
        listOf(LoweredDouble(Double.NaN) == LoweredDouble(otherDoubleNaN),
            LoweredDouble(-0.0) == LoweredDouble(0.0),
            LoweredDouble(2.0) == LoweredDouble(2.0),
            LoweredDouble(2.0) == LoweredDouble(3.0)))
    println("[data_class_float_equality] " +
        listOf(LoweredFloat(Float.NaN) == LoweredFloat(otherFloatNaN),
            LoweredFloat(-0.0f) == LoweredFloat(0.0f),
            LoweredFloat(2.0f) == LoweredFloat(2.0f),
            LoweredFloat(2.0f) == LoweredFloat(3.0f)))
    println("[data_class_nullable_double_equality] " +
        listOf(LoweredNullableDouble(null) == LoweredNullableDouble(null),
            LoweredNullableDouble(null) == LoweredNullableDouble(0.0),
            LoweredNullableDouble(Double.NaN) == LoweredNullableDouble(otherDoubleNaN),
            LoweredNullableDouble(-0.0) == LoweredNullableDouble(0.0)))
    println("[data_class_nullable_float_equality] " +
        listOf(LoweredNullableFloat(null) == LoweredNullableFloat(null),
            LoweredNullableFloat(null) == LoweredNullableFloat(0.0f),
            LoweredNullableFloat(Float.NaN) == LoweredNullableFloat(otherFloatNaN),
            LoweredNullableFloat(-0.0f) == LoweredNullableFloat(0.0f)))
}

private object PrintedSingletonFixture {
    override fun toString(): String = "I am Singleton"
}
private fun caseObjectOverrideIsUsedByPrintAndPrintln() {
    println(PrintedSingletonFixture)
    print(PrintedSingletonFixture)
    println()
}

private fun caseDataClassScalarEquality() {
    val absent = LoweredNullableScalars(null, null, null)
    val present = LoweredNullableScalars(1000, 1000L, true)
    println("[data_class_nullable_scalars] " +
        listOf(absent == LoweredNullableScalars(null, null, null),
            present == LoweredNullableScalars(1000, 1000L, true),
            present == LoweredNullableScalars(null, 1000L, true),
            present == LoweredNullableScalars(1000, 999L, true),
            present == LoweredNullableScalars(1000, 1000L, false)))
    val mixed = LoweredMixedScalars(7, 8, Double.NaN, -0.0)
    println("[data_class_mixed_scalars] " +
        listOf(mixed == LoweredMixedScalars(7, 8, Double.NaN, -0.0),
            mixed == LoweredMixedScalars(6, 8, Double.NaN, -0.0),
            mixed == LoweredMixedScalars(7, 9, Double.NaN, -0.0),
            mixed == LoweredMixedScalars(7, 8, 1.0, -0.0),
            mixed == LoweredMixedScalars(7, 8, Double.NaN, 0.0),
            mixed == LoweredMixedScalars(7, 8, Double.NaN, null)))
}

data class LoweredComponent(val value: Int) {
    val Int.value: Int get() = this + 100
    fun extensionValue() = 4.value
}

private fun caseDataClassComponentAndOverflowHash() {
    val instance = LoweredComponent(17)
    val (value) = instance
    println("[data_class_component] ${value}:${instance.extensionValue()}")
    println("[data_class_hash_overflow] ${LoweredHash(Int.MAX_VALUE, Int.MAX_VALUE).hashCode()}")
}

private class LoweredOuter(private val x: Int) {
    inner class Inner(private val y: Int) {
        fun sum() = x + y
    }
}

private fun caseInnerReadsItsOwnOuter() {
    val first = LoweredOuter(100).Inner(3)
    val second = LoweredOuter(-20).Inner(7)
    println("[inner_outer_link] ${first.sum()}:${second.sum()}:${first.sum()}")
}

class Println1Foo(val x: Int) {
    override fun toString(): String = "Foo(" + x + ")"
}
private fun casePrintlnNullableClassNullReceiverPrintsNull() {
    val f: Println1Foo? = null
    println(f)
}

class Println2Foo(val x: Int) {
    override fun toString(): String = "Foo(" + x + ")"
}
private fun casePrintlnNullableClassNonNullReceiverCallsToString() {
    val f: Println2Foo? = Println2Foo(42)
    println(f)
}

data class Println3Point(val x: Int, val y: Int)
private fun casePrintlnNullableDataClassNullReceiverPrintsNull() {
    val p: Println3Point? = null
    println(p)
}

data class Point(val x: Int, val y: Int)
private fun casePrintlnNullableDataClassNonNullReceiverUsesGeneratedToString() {
    val p: Point? = Point(1, 2)
    println(p)
}

private class BundledCompoundFoo(val x: Int) {
    override fun toString(): String = "Foo(" + x + ")"
}
private class BundledCompoundHolder(var s: String)
private fun caseBundledMemberFieldCompoundAssignConvertsPrimitiveAndClassRHS() {
    val h = BundledCompoundHolder("start=")
    h.s += BundledCompoundFoo(1)
    println(h.s)

    val h2 = BundledCompoundHolder("n=")
    h2.s += 42
    println(h2.s)

    val h3 = BundledCompoundHolder("b=")
    h3.s += true
    println(h3.s)

    val h4 = BundledCompoundHolder("nullable=")
    val nf: BundledCompoundFoo? = null
    h4.s += nf
    println(h4.s)
}

open class MultilineObjectBase { open fun describe(): String = "base" }
fun makeMultilineObject(): MultilineObjectBase =
    object : MultilineObjectBase() {
        override fun describe(): String = "anon"
    }
private fun caseObjectLiteralMultilineAfterEquals() { println(makeMultilineObject().describe()) }

open class BareLambdaObjectBase { open fun f(): String = "base" }
fun makeBareLambdaObject(): () -> BareLambdaObjectBase = { object : BareLambdaObjectBase() { override fun f(): String = "anon" } }
private fun caseObjectLiteralBareLambdaOverride() { println(makeBareLambdaObject()().f()) }

open class EmptyBodyObjectBase(val v: Int)
fun makeEmptyBodyObject(x: Int): EmptyBodyObjectBase = object : EmptyBodyObjectBase(x) {}
private fun caseObjectLiteralEmptyBodyConstructorArgs() { println(makeEmptyBodyObject(7).v) }

abstract class ApplyCaptureBase(val lambda: () -> Boolean) { abstract fun fun1(): Int }
class ApplyCaptureOwner(initial: Int) {
    val num = initial
    val discarded: Int = 1.apply {
        object : ApplyCaptureBase({ true }) { override fun fun1(): Int = num }
    }
    val map: Int = 1.apply {
        val obj = object : ApplyCaptureBase({ true }) {
            override fun fun1(): Int = num
        }
        println(obj.fun1())
    }
}
private fun caseObjectLiteralApplyOuterCapture() {
    val x = ApplyCaptureOwner(42)
    println(x.map)
    println(x.discarded)
}


open class FixtureFallbackBase { class FixtureFallbackEntry(val number: Int) }
class FixtureFallbackEntry(val text: String)
class FixtureFallbackChild : FixtureFallbackBase() { fun value() = FixtureFallbackEntry("outer") }
private fun caseFixtureInheritedNestedFallback() { println(FixtureFallbackChild().value().text) }

var fixtureStaticGlobal = "A"

class FixtureStaticInitializerClass {
    init {
        fixtureStaticGlobal += "D"
    }

    companion object {
        init {
            fixtureStaticGlobal += "B"
        }

        init {
            fixtureStaticGlobal += "C"
        }
    }
}

private fun caseFixtureStaticClassInitializer() {
    if (fixtureStaticGlobal != "A") {
        println("fail1: global = $fixtureStaticGlobal")
        return
    }

    FixtureStaticInitializerClass()
    if (fixtureStaticGlobal == "ABCD") println("OK") else println("fail2: global = $fixtureStaticGlobal")
}

inline fun fixtureQualifiedSuperRun(block: () -> String): String = block()

interface FixtureQualifiedLeft { fun value(): String = "left" }
interface FixtureQualifiedRight { fun value(): String = "right" }

class FixtureQualifiedBoth : FixtureQualifiedLeft, FixtureQualifiedRight {
    private inline fun inlineLeft(): String = super<FixtureQualifiedLeft>.value()
    override fun value(): String = super<FixtureQualifiedRight>.value()
    fun throughInline(): String = inlineLeft()
    fun throughLambda(): String = fixtureQualifiedSuperRun { super<FixtureQualifiedLeft>.value() }
}

private fun caseFixtureInlineQualifiedSuper() {
    val both = FixtureQualifiedBoth()
    println(both.throughInline())
    println(both.throughLambda())
    println(both.value())
}

// KUU-2144: local constructor properties must expose their packed array type.

typealias Count = Int
typealias Tag = ULong

@OptIn(ExperimentalUnsignedTypes::class)
private fun case_kuu2144_local_class_primitive_vararg_property() {
    class BooleanHolder(vararg val values: Boolean) {
        val initialSize: Int = values.size
        fun read(): BooleanArray = values
    }
    val booleanValues: BooleanArray = BooleanHolder(true, false).read()
    println(booleanValues[0])
    println(booleanValues[1])
    println(BooleanHolder().values.size)
    println(BooleanHolder(*booleanArrayOf(true, false)).initialSize)
    class ByteHolder(vararg val values: Byte) {
        val initialSize: Int = values.size
        fun read(): ByteArray = values
    }
    val byteValues: ByteArray = ByteHolder(1.toByte(), 2.toByte()).read()
    println(byteValues[0])
    println(byteValues[1])
    println(ByteHolder().values.size)
    println(ByteHolder(*byteArrayOf(1.toByte(), 2.toByte())).initialSize)
    class ShortHolder(vararg val values: Short) {
        val initialSize: Int = values.size
        fun read(): ShortArray = values
    }
    val shortValues: ShortArray = ShortHolder(1.toShort(), 2.toShort()).read()
    println(shortValues[0])
    println(shortValues[1])
    println(ShortHolder().values.size)
    println(ShortHolder(*shortArrayOf(1.toShort(), 2.toShort())).initialSize)
    class IntHolder(vararg val values: Int) {
        val initialSize: Int = values.size
        fun read(): IntArray = values
    }
    val intValues: IntArray = IntHolder(1, 2).read()
    println(intValues[0])
    println(intValues[1])
    println(IntHolder().values.size)
    println(IntHolder(*intArrayOf(1, 2)).initialSize)
    class LongHolder(vararg val values: Long) {
        val initialSize: Int = values.size
        fun read(): LongArray = values
    }
    val longValues: LongArray = LongHolder(1L, 2L).read()
    println(longValues[0])
    println(longValues[1])
    println(LongHolder().values.size)
    println(LongHolder(*longArrayOf(1L, 2L)).initialSize)
    class CharHolder(vararg val values: Char) {
        val initialSize: Int = values.size
        fun read(): CharArray = values
    }
    val charValues: CharArray = CharHolder('a', 'b').read()
    println(charValues[0])
    println(charValues[1])
    println(CharHolder().values.size)
    println(CharHolder(*charArrayOf('a', 'b')).initialSize)
    class FloatHolder(vararg val values: Float) {
        val initialSize: Int = values.size
        fun read(): FloatArray = values
    }
    val floatValues: FloatArray = FloatHolder(1.5f, 2.5f).read()
    println(floatValues[0])
    println(floatValues[1])
    println(FloatHolder().values.size)
    println(FloatHolder(*floatArrayOf(1.5f, 2.5f)).initialSize)
    class DoubleHolder(vararg val values: Double) {
        val initialSize: Int = values.size
        fun read(): DoubleArray = values
    }
    val doubleValues: DoubleArray = DoubleHolder(1.5, 2.5).read()
    println(doubleValues[0])
    println(doubleValues[1])
    println(DoubleHolder().values.size)
    println(DoubleHolder(*doubleArrayOf(1.5, 2.5)).initialSize)
    class UByteHolder(vararg val values: UByte) {
        val initialSize: Int = values.size
        fun read(): UByteArray = values
    }
    val uByteValues: UByteArray = UByteHolder(1u.toUByte(), 2u.toUByte()).read()
    println(uByteValues[0])
    println(uByteValues[1])
    println(UByteHolder().values.size)
    println(UByteHolder(*ubyteArrayOf(1u.toUByte(), 2u.toUByte())).initialSize)
    class UShortHolder(vararg val values: UShort) {
        val initialSize: Int = values.size
        fun read(): UShortArray = values
    }
    val uShortValues: UShortArray = UShortHolder(1u.toUShort(), 2u.toUShort()).read()
    println(uShortValues[0])
    println(uShortValues[1])
    println(UShortHolder().values.size)
    println(UShortHolder(*ushortArrayOf(1u.toUShort(), 2u.toUShort())).initialSize)
    class UIntHolder(vararg val values: UInt) {
        val initialSize: Int = values.size
        fun read(): UIntArray = values
    }
    val uIntValues: UIntArray = UIntHolder(1u, 2u).read()
    println(uIntValues[0])
    println(uIntValues[1])
    println(UIntHolder().values.size)
    println(UIntHolder(*uintArrayOf(1u, 2u)).initialSize)
    class ULongHolder(vararg val values: ULong) {
        val initialSize: Int = values.size
        fun read(): ULongArray = values
    }
    val uLongValues: ULongArray = ULongHolder(1uL, 2uL).read()
    println(uLongValues[0])
    println(uLongValues[1])
    println(ULongHolder().values.size)
    println(ULongHolder(*ulongArrayOf(1uL, 2uL)).initialSize)
    class Aliased(vararg var counts: Count) { fun read(): IntArray = counts }
    val aliased = Aliased(3, 4)
    aliased.counts = intArrayOf(5)
    println(aliased.read()[0])
    class UnsignedAlias(vararg val tags: Tag)
    val tags: ULongArray = UnsignedAlias(7uL).tags
    println(tags[0])
    class References(vararg val words: String)
    val words: Array<out String> = References("x", "y").words
    println(words[1])
    class Nullable(vararg val numbers: Int?)
    val numbers: Array<out Int?> = Nullable(null, 9).numbers
    println(numbers[0])
    println(numbers[1])
}
