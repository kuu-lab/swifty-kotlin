import kotlin.reflect.KCallable
import kotlin.reflect.full.primaryConstructor
import kotlin.reflect.typeOf
import kotlin.reflect.KType

private fun combine(value: Int, offset: Int): Int = value + offset

private fun combine(value: String, suffix: String): String = value + suffix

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

fun main() {
    caseBoundCrossinlineReference()
    caseVarargAndDefaultReferenceAdaptation()
    println("[constructor_reflection_to_string_renders_jvm_signature]")
    caseConstructorReflectionToStringRendersJvmSignature()
    println("[overloaded_callable_reference] ${caseOverloadedCallableReference()}")
    println("[bound_callable_reference] ${caseBoundCallableReference()}")
    println("[overloaded_member_callable_reference] ${caseOverloadedMemberCallableReference()}")
    println("[callable_reference_sam_conversion] ${caseCallableReferenceSamConversion()}")
    caseReifiedTokenThroughLambda()
    caseKuu4022ReifiedTypeEquality()
    caseKuu4022ReifiedTypeCapture()
}
