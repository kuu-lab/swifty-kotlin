import kotlin.reflect.full.primaryConstructor
import kotlin.reflect.typeOf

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

private fun caseReifiedTokenThroughLambda() {
    println("[reified_token_through_lambda] ${throughCapturedTokenLambda<String>()}:${throughCapturedTokenLambda<Int>()}")
}

fun main() {
    println("[constructor_reflection_to_string_renders_jvm_signature]")
    caseConstructorReflectionToStringRendersJvmSignature()
    println("[overloaded_callable_reference] ${caseOverloadedCallableReference()}")
    println("[bound_callable_reference] ${caseBoundCallableReference()}")
    println("[overloaded_member_callable_reference] ${caseOverloadedMemberCallableReference()}")
    println("[callable_reference_sam_conversion] ${caseCallableReferenceSamConversion()}")
    caseReifiedTokenThroughLambda()
}
