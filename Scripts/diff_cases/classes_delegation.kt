import kotlin.properties.Delegates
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

private fun caseEdgeComparableMaxOfMinOfUserDefinedCompareTo() {
    val v1 = EdgeComparableMaxOfMinOfUserDefinedCompareToVersion(1, 2)
    val v2 = EdgeComparableMaxOfMinOfUserDefinedCompareToVersion(1, 5)
    println(maxOf(v1, v2))
    println(minOf(v1, v2))
}

fun main() {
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
    println("[edge_local_delegate_boolean]")
    caseEdgeLocalDelegateBoolean()
    println("[edge_member_lazy_delegate_captures_label]")
    caseEdgeMemberLazyDelegateCapturesLabel()
    println("[edge_member_lazy_delegate_uses_typed_instance_state]")
    caseEdgeMemberLazyDelegateUsesTypedInstanceState()
    println("[edge_member_lazy_delegate_per_instance_storage]")
    caseEdgeMemberLazyDelegatePerInstanceStorage()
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
}
