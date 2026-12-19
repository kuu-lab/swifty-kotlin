import kotlin.reflect.KProperty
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

fun main() {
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
    println("[class_delegation] ${caseClassDelegation()}")
    println("[local_class_capture] ${caseLocalClassCapture()}")
    println("[local_subclass_inherited_capture] ${caseLocalSubclassInheritedCapture()}")
    println("[kuu_2960_shared_capture_cells]")
    caseKuu2960SharedCaptureCells()
    println("[kuu_2960_inline_inner_outer]")
    caseKuu2960InlineInnerOuter()
    println("[kuu_2960_generic_inner_outer]")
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
}
