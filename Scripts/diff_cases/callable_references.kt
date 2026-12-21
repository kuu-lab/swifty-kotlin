import VarargCallableReferenceHost.foo
import kotlin.reflect.KCallable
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
    caseStringPlusCallableArrayFold()
    caseInlineInnerConstructorReference()
    caseDefaultedCallableReferenceThroughGeneric()
    caseImportedObjectVarargReference()
    println("[constructor_reflection_to_string_renders_jvm_signature]")
    caseConstructorReflectionToStringRendersJvmSignature()
    println("[overloaded_callable_reference] ${caseOverloadedCallableReference()}")
    println("[bound_callable_reference] ${caseBoundCallableReference()}")
    println("[overloaded_member_callable_reference] ${caseOverloadedMemberCallableReference()}")
    println("[callable_reference_sam_conversion] ${caseCallableReferenceSamConversion()}")
    caseReifiedTokenThroughLambda()
}
