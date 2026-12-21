import VarargCallableReferenceHost.foo
import kotlin.reflect.KCallable
import kotlin.reflect.KMutableProperty
import kotlin.reflect.KMutableProperty1
import kotlin.reflect.KProperty
import kotlin.reflect.KProperty1
import kotlin.reflect.full.*
import kotlin.reflect.full.primaryConstructor
import kotlin.coroutines.*
import kotlin.reflect.typeOf
import kotlin.reflect.KType

private fun combine(value: Int, offset: Int): Int = value + offset

private fun combine(value: String, suffix: String): String = value + suffix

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

private fun caseConstructorReflectionToStringRendersJvmSignature() {
    println(C::class.primaryConstructor)
    println(C::class.constructors)
    println(C::x.toString())
    println(C::class.constructors.first().name)
    println(C::df)
}

private class MutablePropertyOwner(val c1: Int, var c2: String)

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

fun main() {
    caseBoundCrossinlineReference()
    caseVarargAndDefaultReferenceAdaptation()
    println("[migrated_virtual_vararg_callable_reference]")
    case_migrated_virtual_vararg_callable_reference()
    println("[migrated_sam_explicit_callable_reference_comparator]")
    case_migrated_sam_explicit_callable_reference_comparator()
    println("[migrated_sam_explicit_function_value_comparator]")
    case_migrated_sam_explicit_function_value_comparator()
    caseStringPlusCallableArrayFold()
    caseInlineInnerConstructorReference()
    caseDefaultedCallableReferenceThroughGeneric()
    caseImportedObjectVarargReference()
    println("[constructor_reflection_to_string_renders_jvm_signature]")
    caseConstructorReflectionToStringRendersJvmSignature()
    caseMemberMutableProperty()
    println("[overloaded_callable_reference] ${caseOverloadedCallableReference()}")
    caseDirectlyTypedSuspendAdapters()
    caseInheritedCallableDefaults()
    caseNonSuspendReferenceToSuspendParameter()
    caseTypedConstructorReferences()
    println("[bound_callable_reference] ${caseBoundCallableReference()}")
    println("[overloaded_member_callable_reference] ${caseOverloadedMemberCallableReference()}")
    println("[callable_reference_sam_conversion] ${caseCallableReferenceSamConversion()}")
    caseReifiedTokenThroughLambda()
    caseKuu4022ReifiedTypeEquality()
    caseKuu4022ReifiedTypeCapture()
}
