import kotlin.reflect.KFunction
import VarargCallableReferenceHost.foo
import kotlin.reflect.KCallable
import kotlin.reflect.KMutableProperty
import kotlin.reflect.KMutableProperty1
import kotlin.reflect.KProperty
import kotlin.reflect.KProperty0
import kotlin.reflect.KProperty1
import kotlin.reflect.full.*
import kotlin.reflect.full.primaryConstructor
import kotlin.coroutines.*
import kotlin.reflect.typeOf
import kotlin.reflect.KType
import kotlin.reflect.KParameter

private fun kFunctionMetadataCollisionProbe(): Int = 1
private fun caseKFunctionSelectedExtension() {
    fun KFunction<*>.name(): String = "custom-name"
    fun KFunction<*>.isSuspend(): String = "custom-suspend"
    val fn: KFunction<*> = ::kFunctionMetadataCollisionProbe
    println(fn.name())
    println(fn.isSuspend())
    println(fn.name)
    println(fn.isSuspend)
}

private fun caseOrdinaryReflectionLookalikeClasses() {
    class KFunction {
        fun name(): String = "user-name"
        fun isSuspend(): String = "user-suspend"
    }
    class KCallable {
        fun name(): String = "user-callable"
    }
    val f = KFunction()
    println(f.name())
    println(f.isSuspend())
    println(KCallable().name())
}

private class PrimitiveReferenceLabel {
    override fun toString(): String = "label"
}

private class SafeStoredCallableArgumentSnapshot(val action: (Int, Int) -> Int)

private fun safeStoredCallableArgumentSnapshot(present: Boolean) {
    val holder: SafeStoredCallableArgumentSnapshot? =
        if (present) SafeStoredCallableArgumentSnapshot { a, b -> a * 100 + b } else null
    var operand = 10
    println(holder?.action(operand, if (operand == 10) { operand = 20; 15 } else 0))
    println(operand)
    println(holder?.action(operand, 1))
}

private fun casePrimitiveToStringCallableReference() {
    safeStoredCallableArgumentSnapshot(true)
    safeStoredCallableArgumentSnapshot(false)
    val boolToString: (Boolean) -> String = Boolean::toString
    println(boolToString(true))
    println(boolToString(false))
    val sameReference: (Boolean) -> String = Boolean::toString
    println(boolToString == sameReference)
    println(boolToString is kotlin.reflect.KFunction<*>)
    val reflected = boolToString as kotlin.reflect.KFunction<*>
    println(reflected.name)
    println(reflected.call(true))
    println(reflected.call(false))
    val inferred = Boolean::toString
    println(inferred(true))
    println(inferred(false))
    val boundTrue: () -> String = true::toString
    val boundFalse: () -> String = false::toString
    println(boundTrue())
    println(boundFalse())
    println(true.toString())
    println(false.toString())

    val nullableToString: (Boolean?) -> String = Boolean?::toString
    println(nullableToString(null))
    println(nullableToString(true))
    println(nullableToString(false))
    val nullableValue: Boolean? = null
    val nullableBound: () -> String = nullableValue::toString
    println(nullableBound())
    val nullableTrue: Boolean? = true
    val nullableFalse: Boolean? = false
    val nullableBoundTrue: () -> String = nullableTrue::toString
    val nullableBoundFalse: () -> String = nullableFalse::toString
    println(nullableBoundTrue())
    println(nullableBoundFalse())

    val erased: Any = boolToString
    val restored = erased as (Boolean) -> String
    println(restored(true))
    println(restored(false))
    val optional: ((Boolean) -> String)? = boolToString
    println(optional?.invoke(true))
    println(optional?.invoke(false))
    println(listOf(true, false).map(Boolean::toString))

    val anyToString: (Any) -> String = Any::toString
    println(anyToString(PrimitiveReferenceLabel()))
    val boundAny: () -> String = (true as Any)::toString
    println(boundAny())
    val intToString: (Int) -> String = Int::toString
    val longToString: (Long) -> String = Long::toString
    val charToString: (Char) -> String = Char::toString
    val stringToString: (String) -> String = String::toString
    println(intToString(1))
    println(longToString(123L))
    println(charToString('A'))
    println(stringToString("text"))

    val boundChar: () -> String = 'Z'::toString
    val nullableCharToString: (Char?) -> String = Char?::toString
    println(boundChar())
    println('A'.toString())
    println(nullableCharToString(null))
    println(nullableCharToString('A'))
    println((charToString as kotlin.reflect.KFunction<*>).call('B'))

    val floatToString: (Float) -> String = Float::toString
    val boundFloat: () -> String = (1.5f)::toString
    val nullableFloatToString: (Float?) -> String = Float?::toString
    println(floatToString(1.5f))
    println(floatToString(-0.0f))
    println(boundFloat())
    println(1.5f.toString())
    println(nullableFloatToString(null))
    println(nullableFloatToString(-0.0f))
    println((floatToString as kotlin.reflect.KFunction<*>).call(1.5f))

    val doubleToString: (Double) -> String = Double::toString
    val boundDouble: () -> String = (2.5)::toString
    val nullableDoubleToString: (Double?) -> String = Double?::toString
    val nullableNegativeZero: Double? = -0.0
    println(doubleToString(2.5))
    println(doubleToString(-0.0))
    println(boundDouble())
    println(2.5.toString())
    println(nullableDoubleToString(null))
    println(nullableDoubleToString(nullableNegativeZero))
    println((doubleToString as kotlin.reflect.KFunction<*>).call(2.5))

    val boundLong: () -> String = Long.MIN_VALUE::toString
    val nullableLongToString: (Long?) -> String = Long?::toString
    println(longToString(Long.MIN_VALUE))
    println(longToString(Long.MAX_VALUE))
    println(boundLong())
    println(Long.MIN_VALUE.toString())
    println(nullableLongToString(null))
    println(nullableLongToString(1L))
    println((longToString as kotlin.reflect.KFunction<*>).call(Long.MIN_VALUE))

    val ulongToString: (ULong) -> String = ULong::toString
    val boundULong: () -> String = 18446744073709551615uL::toString
    val nullableULongToString: (ULong?) -> String = ULong?::toString
    val nullableHighBit: ULong? = 9223372036854775808uL
    println(ulongToString(0uL))
    println(ulongToString(9223372036854775808uL))
    println(ulongToString(18446744073709551615uL))
    println(boundULong())
    println(18446744073709551615uL.toString())
    println(nullableULongToString(null))
    println(nullableULongToString(nullableHighBit))
    println((ulongToString as kotlin.reflect.KFunction<*>).call(18446744073709551615uL))

    val uintToString: (UInt) -> String = UInt::toString
    val ubyteToString: (UByte) -> String = UByte::toString
    val ushortToString: (UShort) -> String = UShort::toString
    println(uintToString(4294967295u))
    println(ubyteToString(255u.toUByte()))
    println(ushortToString(65535u.toUShort()))
}

private fun combine(value: Int, offset: Int): Int = value + offset

private fun combine(value: String, suffix: String): String = value + suffix

private class MemberReflectionEqualityProbe {
    fun foo() {}
    fun quux(x: Int) {}
    suspend fun susp() {}
    operator fun plus(other: MemberReflectionEqualityProbe): MemberReflectionEqualityProbe = this
    val bar = 42
    var mutableProp = "m"
}

fun f(value: Int): Int = 0
fun f(value: String): String = ""
fun g(value: Int): Int = 0

fun captureInt(function: (Int) -> Int): (Int) -> Int = function

private fun caseOverloadedReferenceEquality() {
    val first = captureInt(::f)
    val second = captureInt(::f)
    println(first == second)
    println(first.hashCode() == second.hashCode())
    println(first == captureInt(::g))
}

private fun caseMemberReflectionHandleEqualsUnboundCallableReference() {
    val c = MemberReflectionEqualityProbe()
    println(MemberReflectionEqualityProbe::class.functions.find { it.name == "foo" } == MemberReflectionEqualityProbe::foo)
    println(MemberReflectionEqualityProbe::class.functions.find { it.name == "quux" } == MemberReflectionEqualityProbe::quux)
    println(MemberReflectionEqualityProbe::class.functions.find { it.name == "susp" } == MemberReflectionEqualityProbe::susp)
    println(MemberReflectionEqualityProbe::class.functions.find { it.name == "plus" } == MemberReflectionEqualityProbe::plus)
    println(MemberReflectionEqualityProbe::class.memberProperties.find { it.name == "bar" } == MemberReflectionEqualityProbe::bar)
    println(MemberReflectionEqualityProbe::class.memberProperties.find { it.name == "mutableProp" } == MemberReflectionEqualityProbe::mutableProp)
    println(MemberReflectionEqualityProbe::class.members.find { it.name == "foo" } == MemberReflectionEqualityProbe::foo)
    println(MemberReflectionEqualityProbe::class.members.find { it.name == "bar" } == MemberReflectionEqualityProbe::bar)
    println(MemberReflectionEqualityProbe::class.functions.find { it.name == "foo" } != c::foo)
    println(MemberReflectionEqualityProbe::class.memberProperties.find { it.name == "bar" } != c::bar)
    println(c::foo == c::foo)
    println(c::bar == c::bar)
    println(MemberReflectionEqualityProbe::foo != MemberReflectionEqualityProbe::quux)
    println(MemberReflectionEqualityProbe::foo == MemberReflectionEqualityProbe::foo)
    println(c::foo != MemberReflectionEqualityProbe()::foo)
    println(MemberReflectionEqualityProbe::class.functions.find { it.name == "foo" }?.hashCode() == MemberReflectionEqualityProbe::foo.hashCode())
    println(MemberReflectionEqualityProbe::class.memberProperties.find { it.name == "bar" }?.hashCode() == MemberReflectionEqualityProbe::bar.hashCode())
}

private class MemberExtensionReflectionProbe {
    var String.ext: Int
        get() = length
        set(value) {}
    fun String.extFn(): Int = length
    val normal: Int = 1
    fun normalFn() = 0
}

private fun caseMemberExtensionsAreExcludedFromOrdinaryMemberAccessors() {
    println(MemberExtensionReflectionProbe::class.memberProperties.any { it.name == "ext" })
    println(MemberExtensionReflectionProbe::class.declaredMemberProperties.any { it.name == "ext" })
    println(MemberExtensionReflectionProbe::class.memberProperties.any { it.name == "normal" })
    println(MemberExtensionReflectionProbe::class.declaredMemberExtensionProperties.any { it.name == "ext" })
    println(MemberExtensionReflectionProbe::class.memberExtensionProperties.any { it.name == "ext" })
    println(MemberExtensionReflectionProbe::class.members.any { it.name == "ext" })
    println(MemberExtensionReflectionProbe::class.memberFunctions.any { it.name == "extFn" })
    println(MemberExtensionReflectionProbe::class.memberFunctions.any { it.name == "normalFn" })
    println(MemberExtensionReflectionProbe::class.memberExtensionFunctions.any { it.name == "extFn" })
    println(MemberExtensionReflectionProbe::class.members.any { it.name == "extFn" })
}

fun typedAdapterIdentity(value: Int): Int = value
fun typedAdapterDefault(value: Int = 42): Int = value
fun launchTypedAdapter(block: suspend () -> Int) {
    block.startCoroutine(object: Continuation<Int> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
    })
}
private fun caseDirectlyTypedSuspendAdapters() {
    println("[typed_suspend_reference_adapters]")
    val direct: suspend (Int) -> Int = ::typedAdapterIdentity
    val omitted: suspend () -> Int = ::typedAdapterDefault
    val unit: (Int) -> Unit = ::typedAdapterIdentity
    println(direct is kotlin.reflect.KFunction<*>)
    println(omitted is kotlin.reflect.KFunction<*>)
    println(unit is kotlin.reflect.KFunction<*>)
    launchTypedAdapter { direct(7) }
    launchTypedAdapter(omitted)
}

interface InheritedCallableApi<T> { fun number(input: T, suffix: String = "!"): String }
open class InheritedCallableIntBase { fun number(input: Int, suffix: String): String = "$input$suffix" }
class InheritedCallableIntLeaf: InheritedCallableIntBase(), InheritedCallableApi<Int>
private fun caseInheritedCallableDefaults() {
    println("[inherited_callable_defaults]")
    val bound: (Int) -> String = InheritedCallableIntLeaf()::number
    val unbound: (InheritedCallableIntLeaf, Int) -> String = InheritedCallableIntLeaf::number
    println(bound(9))
    println(unbound(InheritedCallableIntLeaf(), 10))
}

fun suspendArgumentIdentity(value: Int): Int = value
suspend fun applySuspendArgument(block: suspend (Int) -> Int): Int = block(7)

private fun caseNonSuspendReferenceToSuspendParameter() {
    println("[non_suspend_reference_to_suspend_parameter]")
    val task: suspend () -> Int = { applySuspendArgument(::suspendArgumentIdentity) }
    task.startCoroutine(object: Continuation<Int> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
    })
}


private fun <T> upcastTypedConstructorReference(value: T): T = value
class TypedConstructorReferenceBox<T>(val x: T)
private fun caseTypedConstructorReferences() {
    println("[typed_constructor_references]")
    val g: (Int) -> TypedConstructorReferenceBox<Int> = ::TypedConstructorReferenceBox
    println(g(5).x)
    val p: (Int, String) -> Pair<Int, String> = ::Pair
    println(p(1, "a").second)
    val t: (Int, Int, Int) -> Triple<Int, Int, Int> = ::Triple
    println(t(1, 2, 3).third)
    val e: (String) -> IllegalStateException = ::IllegalStateException
    println(e("m").message)
    val empty: () -> Any = ::Any
    println(empty() != empty())
    val wide: (Long, Double, String) -> Triple<Long, Double, String> = ::Triple
    val triple = wide(4294967297L, -2.5, "wide")
    println(triple.first)
    println(triple.second)
    println(triple.third)
    val ia: (Int) -> IntArray = ::IntArray
    val values = ia(2)
    println(values.size)
    println(values[0])
    values[1] = 7
    println(values[1])
    val erased: Any = values
    println(erased is IntArray)
    println(erased is LongArray)
    try {
        ia(-1)
    } catch (e: NegativeArraySizeException) {
        println("negative size")
    }
    val bytes = upcastTypedConstructorReference<(Int) -> ByteArray>(::ByteArray)(2)
    println(bytes.size)
    println(bytes[0])
    val erasedBytes: Any = bytes
    println(erasedBytes is ByteArray)
}
private fun compareForSam(a: Int, b: Int): Int = a - b

private fun labelForSam(value: Int): String = "v=$value"

private fun transformForSam(value: String): Int = value.length

private fun applyTransformer(transformer: Transformer): Int = transformer.transform("hello")

private fun interface Transformer {
    fun transform(value: String): Int
}

private fun interface Stringify {
    fun render(value: Int): String
}

private class ComparatorHolder(private val bias: Int) {
    fun compare(a: Int, b: Int): Int = a - b + bias
}

fun caseOverloadedCallableReference(): String {
    val number: (Int, Int) -> Int = ::combine
    val text: (String, String) -> String = ::combine
    return "${number(4, 5)}|${text("k", "otlin")}"
}

fun caseBoundCallableReference(): String {
    val prefix = "case"
    val append: (String) -> String = prefix::plus
    return append("X")
}

fun caseOverloadedMemberCallableReference(): String {
    val decimal: (Int) -> String = Int::toString
    val hexadecimal: (Int, Int) -> String = Int::toString
    return "${decimal(42)}|${hexadecimal(255, 16)}"
}

fun caseCallableReferenceSamConversion(): String {
    val fromReference = Comparator<Int>(::compareForSam)
    val fromLambda = Comparator<Int> { a, b -> compareForSam(a, b) }
    val bound = Comparator<Int>(ComparatorHolder(100)::compare)
    val sorted = listOf(5, 1, 3).sortedWith(fromReference)
    return listOf(
        fromReference.compare(3, 5), fromLambda.compare(3, 5), bound.compare(3, 5),
        Stringify(::labelForSam).render(42), applyTransformer(::transformForSam),
        sorted.joinToString(","), listOf(4, 2, 9).sortedWith(fromReference).joinToString(","),
    ).joinToString("|")
}

class C(val x: Int) {
    fun df(a: Int): Int = a + x
}

private fun interface ConstructorReferenceRunnable { fun run() }
private val constructorReferenceRunnable = ::ConstructorReferenceRunnable

private fun constructorReferenceBox(): String {
    val ctor: (() -> Unit) -> ConstructorReferenceRunnable = ::ConstructorReferenceRunnable
    var called = false
    val value = ctor { called = true }
    value.run()
    return if (called) "OK" else "Fail"
}

private fun caseSamConstructorReferenceKFunction() {
    println(if (constructorReferenceRunnable is kotlin.reflect.KFunction<*>) constructorReferenceBox() else "Fail")
}

private fun interface SamDefaultMembersInterface {
    fun foo()
    val value: String get() = helper()
    fun defaultValue(): String = helper()
    private fun helper(): String = "OK"
}

private fun interface SamAnyFunctionRunnable { fun invoke() }

private fun samDefaultInvokeFromAny(value: Any?) {
    val function = value as () -> Unit
    SamAnyFunctionRunnable(function).invoke()
}

private fun caseSamDefaultMembersAndAnyFunction() {
    val value = SamDefaultMembersInterface {}
    println(value.value)
    println(value.defaultValue())

    var called = false
    val function: () -> Unit = { called = true }
    samDefaultInvokeFromAny(function)
    println(if (called) "OK" else "Fail")
}

private fun interface SamCastedAnyRunnable { fun invoke() }

private fun invokeCastedAnyRunnable(a: Any) {
    a as () -> Unit
    SamCastedAnyRunnable(a).invoke()
}

private fun caseSamConstructorAnyFunctionCast() {
    var result = "Fail"
    invokeCastedAnyRunnable { result = "OK" }
    println(result)
}

private fun interface SamCastedNullableAnyRunnable { fun invoke() }

private fun invokeCastedNullableAnyRunnable(a: Any?) {
    a as () -> Unit
    SamCastedNullableAnyRunnable(a).invoke()
}

private fun caseSamConstructorNullableAnyFunctionCast() {
    var called = false
    invokeCastedNullableAnyRunnable { called = true }
    println(if (called) "OK" else "Fail")
}

private fun caseConstructorReflectionToStringRendersJvmSignature() {
    println(C::class.primaryConstructor)
    println(C::class.constructors)
    println(C::x.toString())
    println(C::class.constructors.first().name)
    println(C::df)
}

val kPropertyLookalikeRealProperty: String = "real"

private fun caseKPropertyLookalikeClasses() {
    open class KProperty0 {
        open fun get(): String = "user-get"
        open fun getDelegate(): String = "user-delegate"
    }
    open class KProperty1 {
        open fun getDelegate(value: Int): String = "user-one:$value"
    }
    val p = KProperty0()
    println(p.get())
    println(p.getDelegate())
    println(KProperty1().getDelegate(7))
    val ref: kotlin.reflect.KProperty0<String> = ::kPropertyLookalikeRealProperty
    println(ref.get())
    println(ref.getDelegate())
}

private class MutablePropertyOwner(val c1: Int, var c2: String)

// KUU-1972: function values adapt to SAM parameters through ordinary member resolution.
fun interface callableBatch1_Action { fun run(n: Int): Int }
interface callableBatch1_S { fun callableBatch1_choose(block: callableBatch1_Action): Int }
class callableBatch1_Service : callableBatch1_S {
    override fun callableBatch1_choose(block: callableBatch1_Action): Int = block.run(7)
}
fun callableBatch1_choose(block: (Int) -> Int): String = "outer"
fun callableBatch1_S.callableBatch1_read(action: (Int) -> Int): Int = callableBatch1_choose(action)
fun callableBatch1_explicit(s: callableBatch1_S, action: (Int) -> Int): Int = s.callableBatch1_choose(action)
fun callableBatch1_use(block: callableBatch1_Action): Int = block.run(3)
fun callableBatch1_makeAction(offset: Int): (Int) -> Int = { n -> n + offset }
fun interface callableBatch1_WideAction { fun run(n: Int): Any }
fun callableBatch1_wide(block: callableBatch1_WideAction): Any = block.run(4)
fun interface callableBatch1_TextAction { fun run(callableBatch1_text: String): String }
fun callableBatch1_text(block: callableBatch1_TextAction): String = block.run("SAM")
fun interface callableBatch1_GenericAction<T> { fun run(value: T): T }
fun <T> callableBatch1_generic(block: callableBatch1_GenericAction<T>, value: T): T = block.run(value)
fun callableBatch1_doubleInt(value: Int): Int = value * 2
private fun case_migrated_function_values_adapt_to_sam_member_parameters() {
    val s: callableBatch1_S = callableBatch1_Service()
    val offset = 5
    val action: (Int) -> Int = { n -> n + offset }
    println(s.callableBatch1_read(action))
    println(callableBatch1_explicit(s, action))
    println(callableBatch1_use(action))
    println(callableBatch1_use(block = action))
    println(callableBatch1_use(callableBatch1_makeAction(9)))
    println(s.callableBatch1_choose { n -> n * 2 })
    println(callableBatch1_wide(action))
    val general: (Any) -> Int = { n -> (n as Int) + offset }
    println(callableBatch1_use(general))
    val suffix = "!"
    val textAction: (String) -> String = { value -> value + suffix }
    println(callableBatch1_text(textAction))
    val throwing: (Int) -> Int = { n -> throw IllegalStateException("sam") }
    try {
        callableBatch1_use(throwing)
    } catch (e: IllegalStateException) {
        println("caught")
    }
    println(callableBatch1_generic(::callableBatch1_doubleInt, 7))
    println(callableBatch1_generic(action, 7))
}

// WITH_STDLIB

fun interface callableBatch2_KRunnable {
    fun invoke()
}

fun callableBatch2_isNull(r: callableBatch2_KRunnable?): Boolean {
    if (r == null) return true
    r.invoke()
    return false
}

fun callableBatch2_nullableFun(fromNull: Boolean): (() -> Unit)? =
    if (fromNull) null else {{}}

fun callableBatch2_box(): String {
    if (!callableBatch2_isNull(callableBatch2_nullableFun(true))) return "Fail 1"
    if (callableBatch2_isNull(callableBatch2_nullableFun(false))) return "Fail 2"
    if (!callableBatch2_isNull(null)) return "Fail 3"
    if (callableBatch2_isNull {}) return "Fail 4"
    return "OK"
}

fun callableBatch2_take(r: callableBatch2_KRunnable?): Boolean {
    r?.invoke()
    return r != null
}

fun callableBatch2_minimum(): Boolean {
    val absent: (() -> Unit)? = null
    if (callableBatch2_take(absent)) return false
    val callback: (() -> Unit)? = {}
    return callableBatch2_take(callback)
}

fun callableBatch2_control(): Boolean {
    val callback: () -> Unit = {}
    return callableBatch2_take(callback) && !callableBatch2_take(null) && callableBatch2_take {}
}

private fun case_migrated_nullable_function_values_adapt_to_nullable_sam() {
    println(if (callableBatch2_box() == "OK" && callableBatch2_minimum() && callableBatch2_control()) "OK" else "FAIL")
}

// KUU-2242 / KUU-3425: A receiver SAM lambda exposes its extension receiver as `this`.
fun interface callableBatch3_ReceiverFun { fun String.run(): String }

val callableBatch3_receiverFun = callableBatch3_ReceiverFun { this }
fun callableBatch3_capturedReceiverFun(suffix: String): callableBatch3_ReceiverFun = callableBatch3_ReceiverFun { this + suffix }

fun callableBatch3_box(): String = with(callableBatch3_receiverFun) { "OK".run() }
fun callableBatch3_capturedBox(): String = with(callableBatch3_capturedReceiverFun("!")) { "OK".run() }

private fun case_migrated_receiver_sam_lambda_retains_extension_receiver() {
    println(callableBatch3_box())
    println(callableBatch3_capturedBox())
}

class callableBatch4_Person(val name: String, var age: Int, var label: String)

private fun case_migrated_property_reference_accessor_dispatch() {
    val person = callableBatch4_Person("A", 1, "L")
    println(person.name)
    val boundName: kotlin.reflect.KProperty0<String> = person::name
    println(boundName.name)
    println(boundName.get())
    println(boundName.invoke())
    val boundNameAsProperty: KProperty<String> = boundName
    println(boundNameAsProperty.name)
    val nullableName: kotlin.reflect.KProperty0<String>? = boundName
    println(nullableName?.name)

    val boundAge: kotlin.reflect.KMutableProperty0<Int> = person::age
    println(boundAge.name)
    println(boundAge.get())
    println(boundAge.invoke())
    val boundAgeAsProperty0: kotlin.reflect.KProperty0<Int> = boundAge
    println(boundAgeAsProperty0.get())
    boundAge.set(2)
    println(person.age)

    val boundLabel: kotlin.reflect.KMutableProperty0<String> = person::label
    println(boundLabel.name)
    println(boundLabel.get())
    println(boundLabel.invoke())
    boundLabel.set("M")
    println(person.label)

    val unboundName: KProperty1<callableBatch4_Person, String> = callableBatch4_Person::name
    println(unboundName.name)
    println(unboundName.get(person))
    println(unboundName.invoke(person))
    val unboundNameAsProperty: KProperty<String> = unboundName
    println(unboundNameAsProperty.name)

    val unboundAge: KMutableProperty1<callableBatch4_Person, Int> = callableBatch4_Person::age
    println(unboundAge.name)
    println(unboundAge.get(person))
    println(unboundAge.invoke(person))
    val unboundAgeAsProperty1: KProperty1<callableBatch4_Person, Int> = unboundAge
    println(unboundAgeAsProperty1.get(person))
    unboundAge.set(person, 3)
    println(person.age)

    val unboundLabel: KMutableProperty1<callableBatch4_Person, String> = callableBatch4_Person::label
    println(unboundLabel.name)
    println(unboundLabel.get(person))
    println(unboundLabel.invoke(person))
    unboundLabel.set(person, "N")
    println(person.label)
}

class callableBatch5_Sample(val v: Int) {
    val doubled: Int get() = v * 2
}
class callableBatch5_Counter(var w: Int)
object callableBatch5_Config { val level: Int = 42 }

val callableBatch5_topLevelConst: Int = 7
var callableBatch5_topLevelVar: Int = 9

private fun case_migrated_property_reference_in_function_position() {
    val unbound: (callableBatch5_Sample) -> Int = callableBatch5_Sample::v
    println(unbound(callableBatch5_Sample(1)))

    println(listOf(callableBatch5_Sample(1), callableBatch5_Sample(2)).map(callableBatch5_Sample::v))

    val sample = callableBatch5_Sample(3)
    val bound: () -> Int = sample::v
    println(bound())

    val customGetter: (callableBatch5_Sample) -> Int = callableBatch5_Sample::doubled
    println(customGetter(callableBatch5_Sample(4)))

    val mutableMember: (callableBatch5_Counter) -> Int = callableBatch5_Counter::w
    println(mutableMember(callableBatch5_Counter(5)))

    val singleton: () -> Int = callableBatch5_Config::level
    println(singleton())

    val topConst: () -> Int = ::callableBatch5_topLevelConst
    println(topConst())

    val topVar: () -> Int = ::callableBatch5_topLevelVar
    println(topVar())
}

class callableBatch6_Sample(val v: Int)

fun interface callableBatch6_IntFromSample {
    fun apply(sample: callableBatch6_Sample): Int
}

fun interface callableBatch6_IntSupplier {
    fun get(): Int
}

fun callableBatch6_useSam(f: callableBatch6_IntFromSample): Int = f.apply(callableBatch6_Sample(11))

fun callableBatch6_useSupplier(f: callableBatch6_IntSupplier): Int = f.get()

fun callableBatch6_readV(sample: callableBatch6_Sample): Int = sample.v

private fun case_migrated_property_reference_sam_conversion_dispatch() {
    println(callableBatch6_useSam(callableBatch6_Sample::v))
    println(callableBatch6_useSam(::callableBatch6_readV))
    println(callableBatch6_useSam { sample -> sample.v })
    println(callableBatch6_useSupplier(callableBatch6_Sample(3)::v))
}

// STDLIB-REFLECT-064: KConstructor complete implementation

class PrimaryConstructorCaseSimple

data class PrimaryConstructorCasePerson(val name: String, val age: Int)

class PrimaryConstructorCaseWithSecondary(val x: Int) {
    constructor() : this(0)
}

private fun caseMigratedPrimaryConstructor() {
    // KClass.constructors returns a collection
    val personClass = PrimaryConstructorCasePerson::class
    val constructors = personClass.constructors
    println("Person constructors count: ${constructors.size}")

    // KClass.primaryConstructor
    val primaryCtor = personClass.primaryConstructor
    println("Person has primary constructor: ${primaryCtor != null}")

    // PrimaryConstructorCaseSimple class constructors
    val simpleClass = PrimaryConstructorCaseSimple::class
    val simpleCtors = simpleClass.constructors
    println("Simple constructors count: ${simpleCtors.size}")

    // PrimaryConstructorCaseWithSecondary has both primary and secondary constructors
    val wsClass = PrimaryConstructorCaseWithSecondary::class
    val wsCtors = wsClass.constructors
    println("WithSecondary constructors count: ${wsCtors.size}")
}

fun kparameterCaseInspectIndex(p: KParameter): Int = p.index
fun kparameterCaseInspectName(p: KParameter): String? = p.name
fun kparameterCaseInspectType(p: KParameter): KType = p.type
fun kparameterCaseInspectOptional(p: KParameter): Boolean = p.isOptional
fun kparameterCaseInspectVararg(p: KParameter): Boolean = p.isVararg
fun kparameterCaseInspectKind(p: KParameter): KParameter.Kind = p.kind
fun kparameterCaseInspectKindEntry(): KParameter.Kind = KParameter.Kind.INSTANCE

fun kparameterCaseDescribeKind(p: KParameter): String {
    return when (p.kind) {
        KParameter.Kind.INSTANCE -> "INSTANCE"
        KParameter.Kind.EXTENSION_RECEIVER -> "EXTENSION_RECEIVER"
        else -> "VALUE"
    }
}

fun kparameterCaseLabel(p: KParameter): String {
    val n = p.name ?: "<no-name>"
    val opt = if (p.isOptional) "?" else ""
    return n + opt
}

class KParameterProbe {
    fun call(value: Int = 10, vararg text: String): Int = value + text.size
}
fun String.kparameterProbeExtension(): Int = length
private fun caseMigratedKParameterProperties() {
    val p = KParameterProbe::call.parameters
    for (x in p) {
        println("${kparameterCaseInspectIndex(x)}:${kparameterCaseInspectName(x)}:${kparameterCaseInspectType(x)}:${kparameterCaseInspectOptional(x)}:${kparameterCaseInspectVararg(x)}:${kparameterCaseInspectKind(x)}")
        println(kparameterCaseDescribeKind(x) + ":" + kparameterCaseLabel(x))
    }
    val ext = String::kparameterProbeExtension.parameters.single()
    println(kparameterCaseInspectKindEntry())
    println(kparameterCaseDescribeKind(ext) + ":" + kparameterCaseLabel(ext))
}

private fun caseMemberMutableProperty() {
    println("[member_mutable_property]")
    val p = MutablePropertyOwner::class.memberProperties.first { it.name == "c2" }
    println(p is KMutableProperty<*>)
    println(p is KMutableProperty1<*, *>)
    println(p is KProperty1<*, *>)
    println(p is KProperty<*>)
    val v = MutablePropertyOwner::class.memberProperties.first { it.name == "c1" }
    println(v is KMutableProperty<*>)
    println(v is KMutableProperty1<*, *>)
    println(v is KProperty1<*, *>)
    println(v is KProperty<*>)
    val d = MutablePropertyOwner::class.declaredMemberProperties.first { it.name == "c2" }
    println(d is KMutableProperty<*>)
    println(d is KMutableProperty1<*, *>)
    println((p as? KMutableProperty<*>) != null)
    println((v as? KMutableProperty<*>) == null)
    println(MutablePropertyOwner::c2 is KMutableProperty1<*, *>)
    println(MutablePropertyOwner::c1 !is KMutableProperty<*>)
}

private class CapturedTokenBox<T>
private inline fun <reified U> matchesCapturedStringArgument(): Boolean =
    typeOf<U>().arguments.single().type == typeOf<String>()
private fun <T> invokeCapturedTokenLambda(block: () -> T): T = block()
private inline fun <reified T> throughCapturedTokenLambda(): Boolean =
    invokeCapturedTokenLambda { matchesCapturedStringArgument<CapturedTokenBox<T>>() }

inline fun <reified T> kuu4022Type() = typeOf<T>()
inline fun <reified R> kuu4022ForwardedType() = kuu4022Type<R>()
inline fun <reified T> kuu4022ListType() = typeOf<List<T>>()

private fun caseKuu4022ReifiedTypeEquality() {
    println("[kuu4022_reified_type_equality]")
    println(kuu4022Type<String>() == kuu4022Type<String>())
    println(kuu4022Type<List<String>>() == kuu4022Type<List<String>>())
    println(kuu4022Type<List<String>>() == kuu4022Type<List<Int>>())
    println(kuu4022Type<List<String>>() == typeOf<List<String>>())
    println(kuu4022Type<List<String>>() == typeOf<List<Int>>())
    println(kuu4022Type<List<String>?>() == kuu4022Type<List<String>>())
    println(kuu4022Type<Map<String, Int>>() == kuu4022Type<Map<String, String>>())
    println(kuu4022Type<List<List<String>>>() == kuu4022Type<List<List<Int>>>())
    println(kuu4022Type<List<*>>() == kuu4022Type<List<String>>())
    println(kuu4022Type<List<out String>>() == kuu4022Type<List<String>>())
    println(kuu4022Type<List<String>>().hashCode() == typeOf<List<String>>().hashCode())
    println(kuu4022ForwardedType<List<String>>() == kuu4022Type<List<String>>())
    println(kuu4022ListType<String>() == typeOf<List<String>>())
    println(kuu4022ListType<String>() == typeOf<List<Int>>())
    println(kuu4022Type<String>() == kuu4022Type<Int>())
}

inline fun <reified T> kuu4022CapturedType(): () -> KType = { typeOf<T>() }
inline fun <reified T> kuu4022CapturedArray(n: Int): () -> Array<T?> = { arrayOfNulls<T>(n) }

private fun caseKuu4022ReifiedTypeCapture() {
    println("[kuu4022_reified_type_capture]")
    println(kuu4022CapturedType<List<String>>()() == typeOf<List<String>>())
    println(kuu4022CapturedType<List<String>>()() == typeOf<List<Int>>())
    println(kuu4022CapturedType<List<Int>?>()().isMarkedNullable)
    println(kuu4022CapturedArray<String>(3)().size)
}

private fun caseReifiedTokenThroughLambda() {
    println("[reified_token_through_lambda] ${throughCapturedTokenLambda<String>()}:${throughCapturedTokenLambda<Int>()}")
}

private inline fun crossinlineReferenceBody(crossinline lambda: () -> String) =
    object { fun foo() = lambda.invoke() }.foo()
private class BoundCrossinlineHolder {
    val prop = crossinlineReferenceBody(::bar)
    fun bar() = "OK"
}
private fun caseBoundCrossinlineReference() {
    println("[bound_crossinline_reference]")
    println(BoundCrossinlineHolder().prop)
}

private fun useAdaptedArrayFactory(factory: (Int, Int) -> Array<Int>): Array<Int> = factory(11, 22)
private fun combineAdaptedDefaults(first: Int = 3, second: Int = 4): Int = first * 10 + second
private fun collectAdaptedIntArray(vararg values: Int) {}
private fun isAdaptedReferenceReflective(value: Any): Boolean = value is KCallable<*>

open class VirtualVarargReferenceWords { open fun take(vararg values: String): String = "base:" + values.size }
class VirtualVarargReferenceDerivedWords : VirtualVarargReferenceWords() { override fun take(vararg values: String): String = "derived:" + values.size }

private fun case_migrated_virtual_vararg_callable_reference() {
    val receiver: VirtualVarargReferenceWords = VirtualVarargReferenceDerivedWords()
    val scalar: (String) -> String = receiver::take
    println(scalar("x"))
}

// BUG-048: a callable reference used in SAM-conversion position
// (`Comparator<Int>(::samCallableRefCompare)`) must be lowered to an object implementing
// the functional interface, exactly like the equivalent lambda literal.
// It used to be lowered as a bare callable value, so interface dispatch on
// the result crashed at runtime with a vtable/itable lookup failure.
fun samCallableRefCompare(a: Int, b: Int): Int = a - b

fun samCallableRefLabel(value: Int): String = "v=$value"

fun interface SamCallableRefStringify {
    fun render(value: Int): String
}

class SamCallableRefHolder(val bias: Int) {
    fun cmp(a: Int, b: Int): Int = (a - b) + bias
}

private fun case_migrated_sam_explicit_callable_reference_comparator() {
    val fromRef = Comparator<Int>(::samCallableRefCompare)
    println(fromRef.compare(3, 5))

    val fromLambda = Comparator<Int> { a, b -> samCallableRefCompare(a, b) }
    println(fromLambda.compare(3, 5))

    val bound = Comparator<Int>(SamCallableRefHolder(100)::cmp)
    println(bound.compare(3, 5))

    println(SamCallableRefStringify(::samCallableRefLabel).render(42))

    val list = mutableListOf(5, 1, 3)
    list.sortWith(Comparator<Int>(::samCallableRefCompare))
    println(list)
    println(listOf(4, 2, 9).sortedWith(fromRef))
}


// KUU-2164: an explicit SAM constructor accepts a variable of function type,
// not only a lambda literal or callable reference.
fun interface SamFunctionValueStringify {
    fun render(value: Int): String
}

private fun case_migrated_sam_explicit_function_value_comparator() {
    val f: (Int) -> String = { "v=$it" }
    println(SamFunctionValueStringify(f).render(42))

    val cmp: (Int, Int) -> Int = { a, b -> a - b }
    val comparator = Comparator<Int>(cmp)
    println(comparator.compare(3, 5))
    println(listOf(4, 2, 9).sortedWith(comparator))
}

private fun caseVarargAndDefaultReferenceAdaptation() {
    println("[vararg_and_default_reference_adaptation]")
    val factory: (Int, Int) -> Array<Int> = ::arrayOf
    val values = useAdaptedArrayFactory(factory)
    println(values[0])
    println(values[1])

    val noArguments: () -> Int = ::combineAdaptedDefaults
    val oneArgument: (Int) -> Int = ::combineAdaptedDefaults
    val packed: (IntArray) -> Unit = ::collectAdaptedIntArray
    println(noArguments())
    println(oneArgument(8))
    println(isAdaptedReferenceReflective(factory))
    println(isAdaptedReferenceReflective(noArguments))
    println(isAdaptedReferenceReflective(packed))
}

fun lengthFunction(): (String) -> Int = String::length
fun bracket(value: String): String = "[$value]"

fun caseKuu1180StringLengthPropertyReferences() {
    println(listOf("a", "bb").map(String::length))
    val length: (String) -> Int = String::length
    println(length("abc"))
    println(listOf("", "kotlin").map(length))
    val property = String::length
    println(property.get("abcd"))
    println(property("abcde"))
    println(listOf("", "🙂", "e\u0301").map(String::length))
    val bound = "kotlin"::length
    println(bound.get())
    println(bound())
    println("direct".length)
    println(lengthFunction()("return"))
    println(listOf("x", "yy").map(::bracket))
    println(bracket("z"))
}

fun foldCharArrayWithStringPlusReference() = charArrayOf('O', 'K').fold("", String::plus)
private fun caseStringPlusCallableArrayFold() {
    println("[string_plus_callable_array_fold]")
    println(foldCharArrayWithStringPlusReference())
}

class InlineInnerReferenceOwner {
    inner class C(val m: String) {
        fun test(): String {
            m.invokeCapturedInnerConstructor(::C)
            return m
        }
    }
}

inline fun String.invokeCapturedInnerConstructor(g: (String) -> InlineInnerReferenceOwner.C): InlineInnerReferenceOwner.C = g(this)

private fun caseInlineInnerConstructorReference() {
    println("[inline_inner_constructor_reference]")
    println(InlineInnerReferenceOwner().C("OK").test())
}

fun defaultedJoinReference(x: String, y: Char = 'K'): String = x + y
fun <T, U> callAdaptedGenericReference(f: (T) -> U, x: T): U = f(x)
private fun caseDefaultedCallableReferenceThroughGeneric() {
    println("[defaulted_callable_reference_through_generic]")
    println(callAdaptedGenericReference(::defaultedJoinReference, "O"))
}

fun invokeVarargReferenceWithO(fn: (String) -> String): String = fn("O")
object VarargCallableReferenceHost { fun foo(vararg x: String): String = x[0] + "K" }
private fun caseImportedObjectVarargReference() {
    println("[imported_object_vararg_reference]")
    println(invokeVarargReferenceWithO(::foo))
}

// KUU-4137: package-qualified `kotlin.X::member` receivers hit the same
// intrinsic/member paths as the bare `X::member` forms -- `kotlin.Int::plus`
// parses as a memberCall qualifier chain, not a nameRef, so the primitive
// operator reference path must accept the qualified shape too.
val plusRef: (Int, Int) -> Int = kotlin.Int::plus
val timesRef: (Int, Int) -> Int = kotlin.Int::times
val andRef: (Boolean, Boolean) -> Boolean = kotlin.Boolean::and
val orRef = kotlin.Boolean::or
val xorRef = kotlin.Boolean::xor
val notRef: (Boolean) -> Boolean = kotlin.Boolean::not

private fun kuu4137Box(): String {
    if (plusRef(2, 3) != 5) return "Fail plus"
    if (timesRef(2, 3) != 6) return "Fail times"
    if (!andRef(true, true)) return "Fail and"
    if (andRef(true, false)) return "Fail and false"
    if (!orRef(false, true)) return "Fail or"
    if (xorRef(true, true)) return "Fail xor"
    if (!xorRef(true, false)) return "Fail xor true"
    if (!notRef(false)) return "Fail not"
    if (kotlin.Boolean::and.name != "and") return "Fail and.name"
    return "OK"
}

private fun caseKUU4137QualifiedPrimitiveCallableReference() {
    println(kuu4137Box())
    println(kotlin.Boolean::or.name)
    println(listOf(1, 2, 3).fold(0, kotlin.Int::plus))
    println(listOf(true, false).fold(true, kotlin.Boolean::and))
    println(listOf(2L, 3L).fold(1L, kotlin.Long::times))
}

// KUU-4092: unbound `Boolean::and` / `::or` / `::xor` are intrinsic members
// (upstream: `infix fun` members of kotlin.Boolean) with no backing decl, so
// they resolve through the primitive-operator reference path like
// `Boolean::not`. The unique `(Boolean, Boolean) -> Boolean` signature
// resolves without an expected type and KCallable.name reflects the member.
val bundledAndRef: (Boolean, Boolean) -> Boolean = Boolean::and
val bundledOrRef = Boolean::or
val bundledXorRef = Boolean::xor

private fun kuu4092Box(): String {
    if (!bundledAndRef(true, true)) return "Fail andRef"
    if (bundledAndRef(true, false)) return "Fail andRef false"
    if (!bundledOrRef(false, true)) return "Fail orRef"
    if (bundledXorRef(true, true)) return "Fail xorRef"
    if (!bundledXorRef(true, false)) return "Fail xorRef true"
    if (Boolean::and.name != "and") return "Fail and.name"
    if (Boolean::or.name != "or") return "Fail or.name"
    if (Boolean::xor.name != "xor") return "Fail xor.name"
    if ((Boolean::and).let { it(true, false) }) return "Fail let and"
    if (!(Boolean::or).let { it(false, true) }) return "Fail let or"
    if ((Boolean::xor).let { it(true, true) }) return "Fail let xor"
    return "OK"
}

private fun caseKUU4092BooleanBitwiseReference() {
    println(kuu4092Box())
    println(Boolean::and.name)
    println(Boolean::or.name)
    println(Boolean::xor.name)
    println(bundledAndRef(true, false))
    println(bundledOrRef(false, true))
    println(bundledXorRef(true, true))
    println(listOf(true, false).fold(true, Boolean::and))
    println(listOf(false, true).fold(false, Boolean::or))
    println(listOf(true, true).fold(false, Boolean::xor))
}

val invert: (Boolean) -> Boolean = Boolean::not
val flip: (Boolean) -> Boolean = Boolean::flipExtension

fun Boolean.flipExtension(): Boolean = !this

private fun kuu2341Box(): String {
    if ((Boolean::not).let { it(true) } != false) return "Fail 1"
    if ((Boolean::not).let { it(false) } != true) return "Fail 2"
    return if (!invert(true) && invert(false)) "OK" else "FAIL"
}

private fun caseKUU2341BooleanNotReference() {
    println(kuu2341Box())
    println(flip(true))
    println(flip(false))
    println(true.not())
    println(!true)
}

annotation class Label(val value: String = "ok")

@Label("hello")
class Tagged

class Plain

private annotation class A(val v: Int = 1)
private annotation class B
@A
private class AnnotationIdentityTagged
private fun AnnotationIdentityshow(annotation: Annotation) {
    println(annotation.annotationClass)
    println(annotation.annotationClass.simpleName)
}
private fun caseAnnotationClass() {
    println(A().annotationClass)
    AnnotationIdentityshow(A())
    AnnotationIdentityshow(B())
    val annotation: Annotation? = B()
    println(annotation?.annotationClass?.simpleName)
    println(AnnotationIdentityTagged::class.annotations[0].annotationClass)
}

private fun caseKClassFunctionPropertyCollision() {
    fun kotlin.reflect.KClass<*>.simpleName(): String = "custom-simple"
    fun kotlin.reflect.KClass<*>.qualifiedName(): String = "custom-qualified"
    val klass: kotlin.reflect.KClass<*> = String::class
    println(klass.simpleName())
    println(klass.qualifiedName())
    println(Int::class.simpleName())
    println(klass.simpleName)
    println(klass.qualifiedName)
}

private class CompanionRefProbeSample {
    companion object {
        const val maxValue = 1
        val ordinary = 2
    }
}

private class CompanionRefProbeHolder(val value: Int)

private fun CompanionRefProbetake(property: KProperty0<Int>): Int = property.get()
private fun CompanionRefProbetakeInstance(property: KProperty1<CompanionRefProbeHolder, Int>): Int = property.get(CompanionRefProbeHolder(1))

private abstract class CompanionRefProbeChecker {
    fun check(): String = run(CompanionRefProbeSample::maxValue, { value -> value == 1 })
    abstract fun <T1> run(method: KProperty0<T1>, fn: (T1) -> Boolean): String
}

private fun CompanionRefProbebox(): String {
    val original = object : CompanionRefProbeChecker() {
        override fun <T1> run(method: KProperty0<T1>, fn: (T1) -> Boolean): String =
            if (fn(method.get())) "OK" else "FAIL"
    }.check()
    val minimal = CompanionRefProbetake(CompanionRefProbeSample::maxValue)
    val direct = CompanionRefProbeSample.maxValue + CompanionRefProbeSample.ordinary
    val instance = CompanionRefProbetakeInstance(CompanionRefProbeHolder::value)
    return if (original == "OK" && minimal == 1 && direct == 3 && instance == 1) "OK" else "FAIL"
}

private fun caseCompanionPropertyCallableReference() {
    println(CompanionRefProbebox())
}

private fun caseAnnotationReflectionHidesCompilerMetadata() {
    println(Tagged::class.annotations.size)
    println(Plain::class.annotations.size)
}

// KUU-1753: reflected annotations must be instances of the declared class.
private annotation class Named(val value: String)
@Named("wire.Record") class TypedAnnotationProbeTagged
private fun caseOriginalReproducerMatchesJVM() {
    val tags = TypedAnnotationProbeTagged::class.annotations
    println(tags.size)
    println(tags[0].annotationClass.simpleName)
    println(tags[0] is Named)
    println(tags.filterIsInstance<Named>().size)
}

// KUU-4418: reflection-materialized annotation instances render through the
// JVM AnnotationInvocationHandler proxy format — members in memberValues
// order (defaulted members in HashMap order, then required members in
// declaration order), String/Char quoted, arrays as `{a, b}`, KClass as
// `<name>.class`, and nested annotations recursively in proxy format —
// while directly constructed instances keep the bare kotlinc-style
// rendering.
private annotation class M(val z: String = "d", val a: Int = 7)
private annotation class Arr(val names: Array<String>)
private annotation class K(val k: kotlin.reflect.KClass<*>)
private annotation class Outer(val inner: M, val tag: String)
private annotation class Mixed(val a: Int, val b: Int = 5, val c: String)
private annotation class Defs(val p: String = "p", val q: Int, val r: Boolean = true)
private enum class E { CLASS }
private annotation class Full(val e: E, val nums: IntArray, val k: kotlin.reflect.KClass<*>, val flag: Boolean = true)
private annotation class Wrap(val items: Array<M>)

@M @Arr(arrayOf("p", "r")) @K(String::class) @Outer(M(z = "q", a = 2), "t")
@Mixed(1, c = "c") @Defs(q = 9, p = "z") @Full(E.CLASS, intArrayOf(4, 5), Int::class)
@Wrap(arrayOf(M(z = "x", a = 1), M()))
private class AnnotationProxyProbeTarget

private fun caseAnnotationProxyToStringMatchesJVM() {
    for (a in AnnotationProxyProbeTarget::class.annotations) println(a)
    println("---")
    println(M())
    println(Arr(arrayOf("p", "r")))
    println(Outer(M(z = "q", a = 2), "t"))
    println(Mixed(1, c = "c"))
    println(Defs(q = 9, p = "z"))
    println(Full(E.CLASS, intArrayOf(4, 5), Int::class))
    println(Wrap(arrayOf(M(z = "x", a = 1), M())))
}

inline fun <reified T> typeName(value: T): String = T::class.simpleName ?: "unknown"
inline fun <reified T> T.receiverName(): String = typeName(this)
inline fun <reified T> T.receiverNullable(): Boolean = typeOf<T>().isMarkedNullable
inline fun <reified T> nullableType(value: T): Boolean = typeOf<T>().isMarkedNullable
inline fun <reified T> nameReference(): (T) -> String = ::typeName
inline fun <reified T> lazyNameReference(): () -> ((T) -> String) = { ::typeName }
interface RefMaker<T> { fun reference(): (T) -> String }
inline fun <reified T> objectMaker(): RefMaker<T> = object : RefMaker<T> {
    override fun reference(): (T) -> String = ::typeName
}
inline fun <reified A, reified B> pairName(first: A, second: B): String = typeName(first) + ":" + typeName(second)
inline fun <reified T> nullableReference(): (T?) -> Boolean = ::nullableType
inline fun <reified T> throwingName(value: T): String { throw IllegalStateException(typeName(value)) }
class Holder<T>(val value: T) {
    inline fun <reified U> label(other: U): String = typeName(other) + ":" + value.toString()
}
inline fun <reified T> mapLabels(holder: Holder<Int>, values: List<T>): List<String> = values.map(holder::label)
fun interface GenericName<T> { fun get(value: T): String }
inline fun <reified T> boundSam(holder: Holder<Int>): GenericName<T> = GenericName<T>(holder::label)
inline fun <reified T> nestedObjectMaker(): () -> RefMaker<T> = {
    object : RefMaker<T> { override fun reference(): (T) -> String = ::typeName }
}
fun interface Name { fun get(value: String): String }
fun printSam(name: Name) { println(name.get("sam")) }
fun exceptionName(error: Throwable): String {
    var cause = error
    while (cause.cause != null) cause = cause.cause!!
    return cause::class.simpleName ?: "unknown"
}
private fun caseMigratedReifiedCallableReference() {
    val stringName: (String) -> String = ::typeName
    val intName: (Int) -> String = ::typeName
    val nullableName: (String?) -> String = ::typeName
    println(stringName("a"))
    println(intName.invoke(1))
    println(nullableName(null))
    val nullableFlag: (String?) -> Boolean = ::nullableType
    val nonNullableFlag: (String) -> Boolean = ::nullableType
    println(nullableFlag(null))
    println(nonNullableFlag("a"))
    val escapedString = nameReference<String>()
    val escapedInt = nameReference<Int>()
    println(escapedString("b"))
    println(escapedInt(2))
    println(escapedString("c"))
    val delayedString = lazyNameReference<String>()
    val delayedInt = lazyNameReference<Int>()
    println(delayedString()("delayed"))
    println(delayedInt()(4))
    println(objectMaker<String>().reference()("object"))
    val holder = Holder(3)
    val bound: (String) -> String = holder::label
    println(bound("bound"))
    println(listOf("x", "y").map(::typeName))
    printSam(::typeName)
    val pair: (String, Int) -> String = ::pairName
    println(pair("first", 5))
    println(nullableReference<String>()(null))
    val throwing: (String) -> String = ::throwingName
    try { throwing("throw") } catch (error: IllegalStateException) { println(error.message) }
    println(mapLabels(holder, listOf("first", "second")))
    println(boundSam<String>(holder).get("generic-sam"))
    println(nestedObjectMaker<String>()().reference()("nested-object"))
    val receiverOnly = "receiver"::receiverName
    println(receiverOnly())
    val receiverFunction: String.() -> String = String::receiverName
    println("function".receiverFunction())
    val nullableReceiver: String? = null
    val nullableReceiverOnly = nullableReceiver::receiverNullable
    val nullableReceiverContextual: () -> Boolean = nullableReceiver::receiverNullable
    println(nullableReceiverOnly())
    println(nullableReceiverContextual())
    val unboundNullableReceiver: (String?) -> Boolean = String?::receiverNullable
    println(unboundNullableReceiver(null))
    val reflected = stringName as KFunction<*>
    println(reflected.name)
    println(reflected.isInline)
    println(reflected.parameters.size)
    try { reflected.call("reflect") } catch (error: Throwable) { println(exceptionName(error)) }
}


// KUU-1723: explicit invocation uses the reference's function signature.
fun add(a: Int, b: Int): Int = a + b
fun subtract(a: Int, b: Int): Int = a - b
fun zero(): Int = 12
fun Int.bump(delta: Int): Int = this + delta
fun <T> identity(value: T): T = value
fun apply(block: () -> Int): Int = block()
fun applyOne(block: (Int) -> Int): Int = block(14)
fun applyAt(value: Int, block: () -> Int): Int = value + block()
fun asByte(value: Byte): Int = value.toInt()
fun inferredReference() = ::add
fun inferredHigherOrderReference() = ::applyOne
fun forwardReference() = ::applyLater
fun applyLater(block: (Int) -> Int): Int = block(20)
inline fun explicitInline(block: (Int) -> Int): Int = block(30)
fun nullableReference(present: Boolean) = if (present) ::add else null
class Counter(val seed: Int) {
    fun add(value: Int): Int = seed + value
    fun applyMapped(block: (Int) -> Int): Int = block(seed)
}
class Operator {
    operator fun invoke(value: Int): Int = value + 20
}

private class StoredCallableArgumentSnapshot(val action: (Int, Int) -> Int)

private fun caseMigratedExplicitCallableReference() {
    val reference = ::add
    println(reference.invoke(3, 4))
    println(reference(3, 4))
    val typedInvoke: (Int, Int) -> Int = ::add
    var n = 10
    println(typedInvoke.invoke(n, if (n == 10) { n = 20; 15 } else 0))
    println(n)
    n = 10
    val typedLambda: (Int, Int) -> Int = { a, b -> a - b }
    println(typedLambda.invoke(n, if (n == 10) { n = 20; 15 } else 0))
    println(n)
    println(typedInvoke.invoke(n, 1))
    println(reference.name)
    println(reference.call(3, 4))
    var changing = ::add
    changing = ::subtract
    println(changing.invoke(9, 4))
    val bound = Counter(10)::add
    val unbound = Counter::add
    println(bound.invoke(2))
    println(unbound.invoke(Counter(10), 3))
    val boundExtension = 5::bump
    val unboundExtension = Int::bump
    println(boundExtension.invoke(2))
    println(unboundExtension.invoke(5, 3))
    val constructor = ::Counter
    println(constructor.invoke(8).add(2))
    val noArgs = ::zero
    println(noArgs.invoke())
    val generic: (String) -> String = ::identity
    println(generic.invoke("generic"))
    val higherOrder = ::apply
    println(higherOrder.invoke { 14 })
    val contextual = ::applyOne
    println(contextual.invoke { it + 1 })
    val byte = ::asByte
    println(byte.invoke(127))
    val present: ((Int, Int) -> Int)? = ::add
    val absent: ((Int, Int) -> Int)? = null
    println(present?.invoke(3, 4))
    println(absent?.invoke(3, 4))
    val inferredPresent = nullableReference(true)
    val inferredAbsent = nullableReference(false)
    println(inferredPresent?.invoke(3, 4))
    println(inferredAbsent?.invoke(3, 4))
    val receiver: Int.(Int) -> Int = { delta -> this + delta }
    println(receiver.invoke(4, 5))
    println(Operator().invoke(1))
    val imported = inferredReference()
    println(imported.invoke(4, 5))
    println(imported.name)
    println(imported.call(4, 5))
    val returnedHigher = inferredHigherOrderReference()
    println(returnedHigher.invoke { it + 2 })
    println(returnedHigher.name)
    val forwarded = forwardReference()
    println(forwarded.invoke { it + 2 })
    val boundHigher = Counter(10)::applyMapped
    println(boundHigher.invoke { it + 3 })
    val stored = StoredCallableArgumentSnapshot { a, b -> a * 100 + b }
    var operand = 10
    println(stored.action(operand, if (operand == 10) { operand = 20; 15 } else 0))
    println(operand)
    println(stored.action(operand, 1))
    val explicitlyInline = ::explicitInline
    println(explicitlyInline.invoke { it + 1 })
    val receiverReference: Int.(() -> Int) -> Int = ::applyAt
    println(receiverReference.invoke(10) { 2 })
    val thrown = IllegalStateException("callback")
    val throwing = ::apply
    try {
        throwing.invoke { throw thrown }
        println("missed exception")
    } catch (e: IllegalStateException) {
        println(e === thrown)
    }
}

fun main() {
    println("[kfunction_selected_extension]")
    caseKFunctionSelectedExtension()
    caseOrdinaryReflectionLookalikeClasses()
    println("[migrated_explicit_callable_reference]")
    caseMigratedExplicitCallableReference()

    println("[migrated_reified_callable_reference]")
    caseMigratedReifiedCallableReference()

    println("[annotation_reflection_hides_compiler_metadata]")
    caseAnnotationReflectionHidesCompilerMetadata()
    println("[annotation_instance_class_identity]")
    caseAnnotationClass()
    println("[kclass_function_property_collision]")
    caseKClassFunctionPropertyCollision()
    println("[companion_property_callable_reference]")
    caseCompanionPropertyCallableReference()
    println("[kuu_4092_boolean_bitwise_reference]")
    caseKUU4092BooleanBitwiseReference()
    println("[kuu_2341_boolean_not_reference]")
    caseKUU2341BooleanNotReference()
    println("[kuu_4137_qualified_primitive_callable_reference]")
    caseKUU4137QualifiedPrimitiveCallableReference()
    println("[migrated_primary_constructor]")
    caseMigratedPrimaryConstructor()
    println("[migrated_kparameter_properties]")
    caseMigratedKParameterProperties()
    caseBoundCrossinlineReference()
    caseVarargAndDefaultReferenceAdaptation()
    println("[migrated_virtual_vararg_callable_reference]")
    case_migrated_virtual_vararg_callable_reference()
    println("[migrated_sam_explicit_callable_reference_comparator]")
    case_migrated_sam_explicit_callable_reference_comparator()
    println("[migrated_sam_explicit_function_value_comparator]")
    case_migrated_sam_explicit_function_value_comparator()
    println("[kuu1180_string_length_property_references]")
    caseKuu1180StringLengthPropertyReferences()
    caseStringPlusCallableArrayFold()
    caseInlineInnerConstructorReference()
    caseDefaultedCallableReferenceThroughGeneric()
    caseImportedObjectVarargReference()
    println("[constructor_reflection_to_string_renders_jvm_signature]")
    caseConstructorReflectionToStringRendersJvmSignature()
    println("[kproperty_lookalike_classes]")
    caseKPropertyLookalikeClasses()
    println("[migrated_function_values_adapt_to_sam_member_parameters]")
    case_migrated_function_values_adapt_to_sam_member_parameters()
    println("[migrated_nullable_function_values_adapt_to_nullable_sam]")
    case_migrated_nullable_function_values_adapt_to_nullable_sam()
    println("[migrated_receiver_sam_lambda_retains_extension_receiver]")
    case_migrated_receiver_sam_lambda_retains_extension_receiver()
    println("[migrated_property_reference_accessor_dispatch]")
    case_migrated_property_reference_accessor_dispatch()
    println("[migrated_property_reference_in_function_position]")
    case_migrated_property_reference_in_function_position()
    println("[migrated_property_reference_sam_conversion_dispatch]")
    case_migrated_property_reference_sam_conversion_dispatch()
    caseMemberMutableProperty()
    println("[primitive_tostring_callable_reference]")
    casePrimitiveToStringCallableReference()
    println("[overloaded_callable_reference] ${caseOverloadedCallableReference()}")
    caseDirectlyTypedSuspendAdapters()
    caseInheritedCallableDefaults()
    caseNonSuspendReferenceToSuspendParameter()
    caseTypedConstructorReferences()
    println("[member_reflection_handle_callable_equality]")
    caseMemberReflectionHandleEqualsUnboundCallableReference()
    println("[overloaded_reference_equality]")
    caseOverloadedReferenceEquality()
    println("[member_extension_reflection_accessor_visibility]")
    caseMemberExtensionsAreExcludedFromOrdinaryMemberAccessors()
    println("[bound_callable_reference] ${caseBoundCallableReference()}")
    println("[overloaded_member_callable_reference] ${caseOverloadedMemberCallableReference()}")
    println("[callable_reference_sam_conversion] ${caseCallableReferenceSamConversion()}")
    println("[sam_constructor_reference_kfunction]")
    caseSamConstructorReferenceKFunction()
    println("[sam_default_members_and_any_function]")
    caseSamDefaultMembersAndAnyFunction()
    println("[sam_constructor_any_function_cast]")
    caseSamConstructorAnyFunctionCast()
    println("[sam_constructor_nullable_any_function_cast]")
    caseSamConstructorNullableAnyFunctionCast()
    caseReifiedTokenThroughLambda()
    caseKuu4022ReifiedTypeEquality()
    caseKuu4022ReifiedTypeCapture()
    println("[typed_annotation_instances]")
    caseOriginalReproducerMatchesJVM()
    println("[annotation_proxy_to_string]")
    caseAnnotationProxyToStringMatchesJVM()
}
