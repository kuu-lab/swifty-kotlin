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

// KUU-3812: `KFunctionN.returnType` on a callable reference to a *generic*
// function needs an ABI-only adapter (erased parameter inputs), but the
// value still exposes KCallable reflection metadata. Previously the adapter
// hid KCallable identity, so `.returnType` fell back to an itable dispatch
// and crashed with KSWIFTK-RUNTIME-0001. The return type renders the literal
// type variable (`T`, `kotlin.Pair<T, U>`), matching JVM kotlin-reflect.
fun <T> foo(x: T) = x
fun <T, U> pair(a: T, b: U): Pair<T, U> = Pair(a, b)
fun plain(x: Int) = x + 1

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

fun caseLocalClassCapture(): String {
    var value = 4
    class Capture {
        fun read(): Int = value
    }

    val capture = Capture()
    value += 3
    return capture.read().toString()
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

interface Named {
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

fun makeNamed(): Named = object : Named {
    override val name: String = "kotlin"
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

fun main() {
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
    println("[map_destructuring_unboxes_primitive_values]")
    caseMapDestructuringUnboxesPrimitiveValues()
    caseDataClassFloatingEquality()
    caseDataClassScalarEquality()
    caseDataClassComponentAndOverflowHash()
    caseInnerReadsItsOwnOuter()
    println("[named_object_implicit_setter_and_lazy_delegate_access]")
    caseNamedObjectImplicitSetterAndLazyDelegateAccess()
    println("[object_literal_captures_primary_constructor_property]")
    caseObjectLiteralCapturesPrimaryConstructorProperty()
    println("[interface_override_inherits_base_default_argument]")
    caseInterfaceOverrideInheritsBaseDefaultArgument()
    println("[class_override_inherits_base_default_argument]")
    caseClassOverrideInheritsBaseDefaultArgument()
    caseGenericOverrideValueClassReturn()
    caseGenericValueClassErasedRead()
    println("[kuu_2914_virtual_call_during_super_init]")
    case_codegen_kuu_2914_virtual_call_during_super_init()
    println("[object_literal_member_nested_interface_delegation] ${case_codegen_object_literal_member_nested_interface_delegation()}")
    println("[kt11634_4] ${case_codegen_kt11634_4()}")
    println("[anonymous_object_interface_delegation_members]")
    case_codegen_anonymous_object_interface_delegation_members()
    println("[kuu_2876_inherited_class_property_itable]")
    case_codegen_kuu_2876_inherited_class_property_itable()
    println("[interface_stored_property_dispatch]")
    case_codegen_interface_stored_property_dispatch()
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
    println("[local_class_capture] ${caseLocalClassCapture()}")
    println("[local_subclass_inherited_capture] ${caseLocalSubclassInheritedCapture()}")
    println("[kuu_2960_shared_capture_cells]")
    caseKuu2960SharedCaptureCells()
    println("[kuu_2960_inline_inner_outer]")
    caseKuu2960InlineInnerOuter()
    println("[kuu_2960_generic_inner_outer]")
    println("[kuu_3812_generic_kfunction_return_type]")
    caseGenericKFunctionReturnType()
    println("[kuu_3404_companion_constructor_argument_init_order]")
    caseCompanionConstructorArgumentInitializationOrder()
    caseKuu2960GenericInnerOuter()
    println("[constructor_arguments_are_evaluated_once]")
    caseConstructorArgumentsAreEvaluatedOnce()
    println("[default_constructor_expressions_are_evaluated_once]")
    caseDefaultConstructorExpressionsAreEvaluatedOnce()
    println("[primary_constructor_var_writes_use_entry_storage]")
    casePrimaryConstructorVarWritesUseEntryStorage()
    println("[secondary_constructor_selection_and_bodies]")
    caseSecondaryConstructorSelectionAndBodies()
    println("[named_arguments_and_defaults_referring_to_earlier_parameters]")
    caseNamedArgumentsAndDefaultsReferringToEarlierParameters()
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
    println("[enum_companion_and_synthetic_members]")
    case_enum_companion_and_synthetic_members()
    println("[enum_interface_dispatch_collections_vararg]")
    case_enum_interface_dispatch_collections_vararg()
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
