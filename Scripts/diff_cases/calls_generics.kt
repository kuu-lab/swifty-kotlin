import kotlin.coroutines.ContinuationInterceptor
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.Int.Companion.MAX_VALUE
import kotlin.Long.Companion.MIN_VALUE as longMin
import kotlin.time.Duration
import kotlin.time.Duration.Companion.INFINITE
import kotlin.time.Duration.Companion.ZERO as zeroDuration
import kotlin.coroutines.*
import kotlin.reflect.*
import kotlin.reflect.KProperty
import kotlin.reflect.KCallable
import kotlin.reflect.KClass
import kotlin.reflect.KFunction1
import kotlin.reflect.KFunction2
import kotlin.reflect.KParameter
import kotlin.reflect.KTypeParameter
import kotlin.reflect.KVisibility
import kotlin.reflect.typeOf
import kotlinx.coroutines.CopyableThrowable
import kotlinx.coroutines.ExperimentalCoroutinesApi

class CoercedCallableReceiver { fun target(): String = "" }

fun captureString(function: (CoercedCallableReceiver) -> String): Any = function
fun captureUnit(function: (CoercedCallableReceiver) -> Unit): Any = function

private fun caseCallableReferenceUnitCoercionEquality() {
    val firstStringReference = captureString(CoercedCallableReceiver::target)
    val secondStringReference = captureString(CoercedCallableReceiver::target)
    val firstUnitReference = captureUnit(CoercedCallableReceiver::target)
    val secondUnitReference = captureUnit(CoercedCallableReceiver::target)
    println(firstStringReference == secondStringReference)
    println(firstUnitReference == secondUnitReference)
    println(firstStringReference == firstUnitReference)
    println(firstUnitReference == firstStringReference)
    println(firstUnitReference.hashCode() == secondUnitReference.hashCode())
}

class CaptureDelegate(var value: Int)
fun capturedOperators(seed: Int) {
    operator fun CaptureDelegate.provideDelegate(thisRef: Any?, property: KProperty<*>): CaptureDelegate = CaptureDelegate(seed)
    operator fun CaptureDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = value + seed
    operator fun CaptureDelegate.setValue(thisRef: Any?, property: KProperty<*>, newValue: Int) { value = newValue - seed }
    var answer by CaptureDelegate(0)
    println(answer)
    answer = 50
    println(answer)
    answer += 2
    println(answer)
    val read = { answer }
    fun readLocal(): Int = answer
    println(read())
    println(readLocal())
    val create = { val nested by CaptureDelegate(0); nested }
    fun createLocal(): Int {
        val nested by CaptureDelegate(0)
        return nested
    }
    println(create())
    println(createLocal())
}

class CountingDelegate
fun mutableCapture() {
    var count = 0
    operator fun CountingDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int {
        count += 1
        return count
    }
    val answer by CountingDelegate()
    println(answer)
    println(answer)
    println(count)
}

private fun case_kuu2023_local_operator_captures() {
    capturedOperators(20)
    mutableCapture()
}

class LocalDelegate
fun localOnly() {
    operator fun LocalDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 3
    val answer by LocalDelegate()
    println(answer)
}

class OuterDelegate
operator fun OuterDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 1
fun nonOperatorFallback() {
    fun OuterDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 4
    val answer by OuterDelegate()
    println(answer)
}
fun ordinaryLocalCall() {
    fun OuterDelegate.read(): Int = 4
    println(OuterDelegate().read())
}
fun inapplicableLocalFallback() {
    operator fun OuterDelegate.getValue(thisRef: String, property: KProperty<*>): Int = 0
    val answer by OuterDelegate()
    println(answer)
}

class MemberDelegate {
    operator fun getValue(thisRef: Any?, property: KProperty<*>): Int = 9
}
fun memberPriority() {
    operator fun MemberDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 0
    val answer by MemberDelegate()
    println(answer)
}
class Owner {
    operator fun LocalDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 7
    fun localPriority() {
        operator fun LocalDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 8
        val answer by LocalDelegate()
        println(answer)
    }
}

class MutableDelegate(var value: Int)
fun mutableLocalOperators() {
    operator fun MutableDelegate.provideDelegate(thisRef: Any?, property: KProperty<*>): MutableDelegate = MutableDelegate(13)
    operator fun MutableDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = value
    operator fun MutableDelegate.setValue(thisRef: Any?, property: KProperty<*>, newValue: Int) { value = newValue }
    var answer by MutableDelegate(0)
    println(answer)
    answer = 14
    println(answer)
}

private fun case_kuu2023_local_operator_controls() {
    localOnly()
    nonOperatorFallback()
    ordinaryLocalCall()
    inapplicableLocalFallback()
    memberPriority()
    Owner().localPriority()
    mutableLocalOperators()
}

// KUU-3743: erased results must be checked at their actual value boundary.
@Suppress("UNCHECKED_CAST")
private fun <T> Any?.CachedErasedUncheckedCast(): T = this as T

private open class CachedErasedParent
private class CachedErasedMarker : CachedErasedParent() {
    override fun toString(): String = "marker"
}
private class CachedErasedTarget : CachedErasedParent()
private class CachedErasedAnyBox(var value: Any? = null)
private class CachedErasedGenericBox<T>(var value: T)

private fun CachedErasedReturnsAny(): Any? = CachedErasedMarker().CachedErasedUncheckedCast<Int?>()
private fun CachedErasedReturnsAnyBlock(): Any? { return CachedErasedMarker().CachedErasedUncheckedCast<Int?>() }
private fun CachedErasedReturnsParent(): CachedErasedParent? = CachedErasedMarker().CachedErasedUncheckedCast<CachedErasedTarget?>()
private fun CachedErasedReturnsTarget(): CachedErasedTarget? = CachedErasedMarker().CachedErasedUncheckedCast<CachedErasedTarget?>()
private fun CachedErasedConditionIsTrue(): Boolean = true
private fun <T> CachedErasedInvokeBlock(block: () -> T): T = block()
@JvmInline
private value class CachedErasedErasedChar(val value: Char)
private fun <A, R> CachedErasedInvokeSecond(first: A, block: () -> R): R = block()
private fun CachedErasedAcceptsAny(value: Any?): Boolean = value is CachedErasedMarker
private fun CachedErasedAcceptsParent(value: CachedErasedParent?): Boolean = value is CachedErasedMarker
private fun <T> CachedErasedIdentity(value: T): T = value
private fun <T> CachedErasedWrongString(): T = Any() as T

open class Tokenizer
class DefaultTokenizer : Tokenizer()
abstract class Grammar<out T> {
    open val tokenizer: Tokenizer by lazy { DefaultTokenizer() }
}
class Demo : Grammar<Int>()

open class MemberBase {
    protected operator fun Lazy<Int>.getValue(thisRef: MemberBase, property: KProperty<*>): Int = 41
}
class MemberGrammar : MemberBase() {
    val answer by lazy { 1 }
}

class ValueDelegate
operator fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 42
class LexicalGrammar {
    operator fun String.getValue(thisRef: LexicalGrammar, property: KProperty<*>): Int = 0
    val answer by ValueDelegate()
}
class WrongArgumentGrammar {
    operator fun ValueDelegate.getValue(thisRef: String, property: KProperty<*>): Int = 0
    val answer by ValueDelegate()
}
operator fun Lazy<Int>.getValue(thisRef: Any?, property: KProperty<*>): Int = 43
class LexicalLazyGrammar {
    val answer by lazy { 1 }
}

private fun caseKuu2008LazyDelegateScopeControls() {
    println(Demo().tokenizer is DefaultTokenizer)
    println(MemberGrammar().answer)
    println(LexicalGrammar().answer)
    println(WrongArgumentGrammar().answer)
    println(LexicalLazyGrammar().answer)
}

private fun caseCachedErasedGenericValueDestinations() {
    try { println(CachedErasedMarker().CachedErasedUncheckedCast<Int?>()) }
    catch (e: ClassCastException) { println("print:CCE") }
    try {
        val value: Any? = CachedErasedMarker().CachedErasedUncheckedCast<CachedErasedTarget?>()
        println("direct-any:" + (value is CachedErasedMarker))
    } catch (e: ClassCastException) { println("direct-any:CCE") }
    try { println("direct-arg:" + CachedErasedAcceptsAny(CachedErasedMarker().CachedErasedUncheckedCast<CachedErasedTarget?>())) }
    catch (e: ClassCastException) { println("direct-arg:CCE") }
    try {
        val value: CachedErasedParent? = CachedErasedMarker().CachedErasedUncheckedCast<CachedErasedTarget?>()
        println("direct-parent:" + (value is CachedErasedMarker))
    } catch (e: ClassCastException) { println("direct-parent:CCE") }
    try { println("direct-parent-arg:" + CachedErasedAcceptsParent(CachedErasedMarker().CachedErasedUncheckedCast<CachedErasedTarget?>())) }
    catch (e: ClassCastException) { println("direct-parent-arg:CCE") }
    try {
        val value: Any? = CachedErasedIdentity(CachedErasedMarker().CachedErasedUncheckedCast<CachedErasedTarget?>())
        println("direct-generic:" + (value is CachedErasedMarker))
    } catch (e: ClassCastException) { println("direct-generic:CCE") }
    try { println("wrong-string:" + CachedErasedWrongString<String>().length) }
    catch (e: ClassCastException) { println("wrong-string:CCE") }
    try {
        val value: Any? = CachedErasedMarker().CachedErasedUncheckedCast<Int>()
        println("nonnull-any:" + (value is CachedErasedMarker))
    } catch (e: ClassCastException) { println("nonnull-any:CCE") }
    try {
        val value: Int? = CachedErasedMarker().CachedErasedUncheckedCast<Int?>()
        println("typed-int:" + value)
    } catch (e: ClassCastException) { println("typed-int:CCE") }

    try { println("return-any:" + (CachedErasedReturnsAny() is CachedErasedMarker)) }
    catch (e: ClassCastException) { println("return-any:CCE") }
    try { println("return-block:" + (CachedErasedReturnsAnyBlock() is CachedErasedMarker)) }
    catch (e: ClassCastException) { println("return-block:CCE") }
    try { println("return-parent:" + (CachedErasedReturnsParent() is CachedErasedMarker)) }
    catch (e: ClassCastException) { println("return-parent:CCE") }
    try { println("return-target:" + (CachedErasedReturnsTarget() != null)) }
    catch (e: ClassCastException) { println("return-target:CCE") }

    var local: Any? = null
    try {
        local = CachedErasedMarker().CachedErasedUncheckedCast<Int?>()
        println("assign-local:" + (local is CachedErasedMarker))
    } catch (e: ClassCastException) { println("assign-local:CCE") }

    val box = CachedErasedAnyBox()
    try {
        box.value = CachedErasedMarker().CachedErasedUncheckedCast<Int?>()
        println("assign-property:" + (box.value is CachedErasedMarker))
    } catch (e: ClassCastException) { println("assign-property:CCE") }

    val genericBox = CachedErasedGenericBox<Int?>(null)
    try {
        genericBox.value = CachedErasedMarker().CachedErasedUncheckedCast<Int?>()
        println("generic-write:ok")
    } catch (e: ClassCastException) { println("generic-write:CCE") }
    try {
        val typed: Int? = genericBox.value
        println("generic-read:" + typed)
    } catch (e: ClassCastException) { println("generic-read:CCE") }

    try {
        val branch: Any? = if (CachedErasedConditionIsTrue()) CachedErasedMarker().CachedErasedUncheckedCast<Int?>() else null
        println("branch-any:" + (branch is CachedErasedMarker))
    } catch (e: ClassCastException) { println("branch-any:CCE") }
    try {
        val branch: Any? = if (CachedErasedConditionIsTrue()) { CachedErasedMarker().CachedErasedUncheckedCast<Int?>() } else { null }
        println("branch-block:" + (branch is CachedErasedMarker))
    } catch (e: ClassCastException) { println("branch-block:CCE") }

    try {
        val supplier: () -> Any? = { CachedErasedMarker().CachedErasedUncheckedCast<Int?>() }
        println("lambda-any:" + (supplier() is CachedErasedMarker))
    } catch (e: ClassCastException) { println("lambda-any:CCE") }
    try {
        val supplier: () -> Any? = {
            if (CachedErasedConditionIsTrue()) CachedErasedMarker().CachedErasedUncheckedCast<Int?>() else null
        }
        println("lambda-branch:" + (supplier() is CachedErasedMarker))
    } catch (e: ClassCastException) { println("lambda-branch:CCE") }
    try {
        val inferred = { CachedErasedMarker().CachedErasedUncheckedCast<Int?>() }
        val value: Any? = inferred()
        println("lambda-inferred:" + (value is CachedErasedMarker))
    } catch (e: ClassCastException) { println("lambda-inferred:CCE") }
    try {
        val value: Any? = CachedErasedInvokeBlock { CachedErasedMarker().CachedErasedUncheckedCast<Int?>() }
        println("lambda-generic:" + (value is CachedErasedMarker))
    } catch (e: ClassCastException) { println("lambda-generic:CCE") }
    println("named-char:" + CachedErasedInvokeSecond<String, Char>(block = { 'n' }, first = "ignored"))
    println("trailing-char:" + CachedErasedInvokeSecond<String, Char>("ignored") { 't' })
    println("named-value-class:" + CachedErasedInvokeSecond<String, CachedErasedErasedChar>(block = { CachedErasedErasedChar('v') }, first = "ignored").value)
    println("trailing-value-class:" + CachedErasedInvokeSecond<String, CachedErasedErasedChar>("ignored") { CachedErasedErasedChar('w') }.value)
    try {
        val supplier: () -> Int? = { CachedErasedMarker().CachedErasedUncheckedCast<Int?>() }
        println("lambda-typed:" + supplier())
    } catch (e: ClassCastException) { println("lambda-typed:CCE") }

    val nullAsAny: Any? = null.CachedErasedUncheckedCast<Int>()
    val nullAsInt: Int? = null.CachedErasedUncheckedCast<Int?>()
    val validInt: Int? = 42.CachedErasedUncheckedCast<Int?>()
    println("null-any:" + (nullAsAny == null))
    println("null-int:" + (nullAsInt == null))
    println("valid-int:" + validInt)
}

// KUU-1231: inferred function references expose KCallable metadata and call.
fun topFn(a: Int) = a + 1

private fun caseFunctionReferenceNameAndCall() {
    val f = ::topFn
    println(f.name)
    println(f.call(3))
    println(f(3))
    println(f.invoke(3))
}

// KUU-2175: Kotlin 2.4.20 includes Serializable among boxed primitive KClass supertypes.

private fun caseBuiltinKClassDirectSupertypes() {
    println(Byte::class.supertypes)
    println(Short::class.supertypes)
    println(Int::class.supertypes)
    println(Long::class.supertypes)
    println(Float::class.supertypes)
    println(Double::class.supertypes)
    println(Number::class.supertypes)
    println(Char::class.supertypes)
    println(Boolean::class.supertypes)
    println(String::class.supertypes)
    println(UInt::class.supertypes)
    println(IntArray::class.supertypes)
    val i: Any = 42
    println(i is Number)
    println(i is Comparable<*>)
    println(Number::class.isInstance(i))
    println(Char::class.isInstance(i))
}

private fun caseBoundClassLiteralMetadata() {
    println(Int::class.simpleName)
    println("x"::class.simpleName)
    val s = "a"
    val stringClass: KClass<out String> = s::class
    println(stringClass.simpleName)
    println(5::class.simpleName)
    val listClass: KClass<out List<Int>> = listOf(1)::class
    println(listClass.isInstance(listOf(2)))
    val erased: Any = s
    println(erased::class == String::class)
    try {
        throw IllegalArgumentException("bound class literal")
    } catch (e: Exception) {
        println(e::class.simpleName)
        println(e::class == IllegalArgumentException::class)
    }
}

private fun caseArrayClassLiteralComponentIdentity() {
    println(Array<Int>::class.qualifiedName)
    println(Array<Int>::class.simpleName)
    println(Array<Int>::class == Array<String>::class)
    println(Array<Int>::class == Array<Int>::class)
    println(Array<Int?>::class == Array<Int>::class)
    println(IntArray::class == IntArray::class)
    println(Array<Int>::class.isInstance(arrayOf(1)))
    println(Array<Int>::class.isInstance(arrayOf("x")))
    println(arrayOf(1)::class == Array<Int>::class)
    println(arrayOf(1)::class == Array<String>::class)
    println(intArrayOf(1)::class == IntArray::class)
    println(Array<Array<Int>>::class == Array<Array<String>>::class)
    println(Array<Array<Int>>::class.isInstance(arrayOf(arrayOf(1))))
    println(Array<Array<String>>::class.isInstance(arrayOf(arrayOf(1))))
    println(Array<Any>::class.isInstance(arrayOf(1)))
    println(Array<Int>::class.isInstance(arrayOf<Any>(1)))
    println(classOf<Array<Int>>() == Array<Int>::class)
    println(classOf<Array<Int>>() == Array<String>::class)
    println(classOf<IntArray>() == IntArray::class)
    println(classOf<Array<Int>>() == Array<Int?>::class)
    println(genericArrayClass<Any>() == genericArrayClass<String>())
    println(genericArrayClass<Int>() == Array<Int>::class)
    println(Array<Int>::class.isInstance(42))
    println(IntArray::class.isInstance(arrayOf(1)))
    println(Array<Int>::class.isInstance(null))
}

private inline fun <reified T> classOf() = T::class
private inline fun <reified T> genericArrayClass() = Array<T>::class

private class DefinitelyNonNullMetadata<T> {
    fun list(): KType = typeOf<List<T & Any>>()
    fun map(): KType = typeOf<Map<String, T & Any>>()
    fun nullableList(): KType = typeOf<List<T & Any>?>()
}
private inline fun <reified R> reifiedDefinitelyNonNullMetadataList(): KType = typeOf<List<R & Any>>()

private fun caseDefinitelyNonNullTypeOfMetadata() {
    println(DefinitelyNonNullMetadata<Any>().list())
    println(DefinitelyNonNullMetadata<Any>().map())
    println(DefinitelyNonNullMetadata<Any>().nullableList())
    println(reifiedDefinitelyNonNullMetadataList<String>())
    println(reifiedDefinitelyNonNullMetadataList<String?>())
}

@OptIn(ExperimentalCoroutinesApi::class)
class CopyableError(val code: Int) : Exception("copy"), CopyableThrowable<CopyableError> {
    override fun createCopy(): CopyableError? = CopyableError(code)
}
@OptIn(ExperimentalCoroutinesApi::class)
class OptOutError : Exception(), CopyableThrowable<OptOutError> {
    override fun createCopy(): OptOutError? = null
}
@OptIn(ExperimentalCoroutinesApi::class)
private fun caseCopyableThrowableRecursiveBound() {
    val error: Throwable = CopyableError(7)
    if (error is CopyableThrowable<*>) {
        println((error.createCopy() as CopyableError).code)
    }
    println(OptOutError().createCopy() == null)
}

private fun caseKTypeClassifierKClassCast() {
    val classifier = Number::class.supertypes[1].classifier
    try {
        val k = classifier as KClass<Any>
        println(k.qualifiedName)
    } catch (e: ClassCastException) {
        println("ClassCastException")
    }
}

annotation class Label(vararg val names: String)
class TextBundle(vararg values: String) { val count: Int = values.size }
class IntBundle(vararg values: Int) { val count: Int = values.size; val total: Int = values[0] + values[1] }
class DoubleBundle(vararg values: Double) { val count: Int = values.size; val total: Double = values[0] + values[1] }
fun isEven(value: Int): Boolean = value % 2 == 0

fun countWithEarlyReturn(values: Collection<Int>): Int {
    return values.count {
        if (it == 1) return 42
        it % 2 == 0
    }
}

private fun caseKuu1926CollectionCountVariants() {
    val values: Collection<Int> = listOf(0, 1, 2)
    println(values.count())
    println(values.count(::isEven))
    println(values.count(predicate = { it > 0 }))
    val lower = 0
    val upper = 2
    var visits = 0
    println(values.count {
        visits++
        it >= lower && it <= upper
    })
    println(visits)
    val predicate: (Int) -> Boolean = { it == 1 }
    println(values.count(predicate))
    val empty: Collection<Int> = emptyList<Int>()
    println(empty.count { true })
    val nullableElements: Collection<Int?> = listOf(null, 1, null)
    println(nullableElements.count { it == null })
    val mutable: MutableCollection<Int> = mutableListOf(0, 1, 2)
    println(mutable.count { it % 2 == 0 })
    val setCollection: Collection<Int> = setOf(0, 1, 2)
    println(setCollection.count { it % 2 == 0 })
    println(mapOf("a" to 0, "b" to 1, "c" to 2).values.count { it % 2 == 0 })
    val nullable: Collection<Int>? = values
    println(nullable?.count { it % 2 == 0 })
    val absent: Collection<Int>? = null
    println(absent?.count { it % 2 == 0 })
    val iterable: Iterable<Int> = Iterable { listOf(0, 1, 2).iterator() }
    println(iterable.count { it % 2 == 0 })
    println(countWithEarlyReturn(values))
    println(listOf(0, 1, 2).count { it % 2 == 0 })
    println(setOf(0, 1, 2).count { it % 2 == 0 })
    println(mapOf("a" to 0, "b" to 1, "c" to 2).count { it.value % 2 == 0 })
    println(sequenceOf(0, 1, 2).count { it % 2 == 0 })
}

private fun caseReflectionConstructorVarargArrays() {
    println(Label("a", "b").names.size)
    println(TextBundle("a", "b").count)
    val labelCtor = Label::class.constructors.single()
    println(labelCtor.parameters.single().type)
    println(labelCtor.parameters.single().isVararg)
    println((labelCtor.call(arrayOf("a", "b")) as Label).names.size)
    val textCtor = TextBundle::class.constructors.single()
    println((textCtor.call(arrayOf("a", "b")) as TextBundle).count)
    val intCtor = IntBundle::class.constructors.single()
    println(intCtor.parameters.single().type)
    val ints = intCtor.call(intArrayOf(2, 3)) as IntBundle
    println(ints.count)
    println(ints.total)
    val doubleCtor = DoubleBundle::class.constructors.single()
    println(doubleCtor.parameters.single().type)
    val doubles = doubleCtor.call(doubleArrayOf(1.25, 2.75)) as DoubleBundle
    println(doubles.count)
    println(doubles.total)
}

private fun caseListUnboundPropertyReference() {
    val size = List<Int>::size
    println(size.get(listOf(1, 2)))
    println(size.get(emptyList<Int>()))
    val mutableSize = MutableList<Int>::size
    println(mutableSize.get(mutableListOf(1, 2, 3)))
}

private data class GenericBox<T>(val value: T)

private fun <T, R> GenericBox<T>.mapValue(transform: (T) -> R): GenericBox<R> =
    GenericBox(transform(value))

private fun selectLabel(value: Int): String = "int:$value"

private fun selectLabel(value: Any): String = "any:$value"

private fun <T : Any> choose(value: T?, fallback: () -> T): T = value ?: fallback()

private fun <T> copyValues(vararg values: T): List<T> = values.toList()

private interface InferenceNode {
    fun <T : InferenceNode> child(code: Int): T? = null
}

private class InferenceBranch : InferenceNode {
    fun parent(): InferenceNode = child(42) ?: this
    fun explicitParent(): InferenceNode = child<InferenceNode>(42) ?: this
    fun directParent(): InferenceNode? = child(42)
}

fun caseGenericOverload(): String {
    val mapped = GenericBox("kotlin").mapValue { it.length }
    val fallback = choose<String>(null) { "fallback" }
    return "${selectLabel(mapped.value)}|${selectLabel(fallback)}"
}

fun <T1> genericStoredFunction1InvokeFromPair(pair: Pair<(T1) -> Unit, T1>) {
    val f = pair.first
    f(pair.second)
}

@JvmInline
value class GenericLambdaNullableAnyValue(val x: Any?)
fun genericLambdaConsumeNullableAnyValue(x: GenericLambdaNullableAnyValue): String = x.x as String
fun <T> genericLambdaProduceNullableAnyValue(fn: () -> T) = fn()
private fun case_migrated_nullable_any_value_class_generic_lambda() { println(genericLambdaConsumeNullableAnyValue(genericLambdaProduceNullableAnyValue { GenericLambdaNullableAnyValue("OK") })) }

fun <T, R> genericLambdaNestedTryFinally(s: R, a: (R) -> T): T {
    try { return a(s) }
    finally { try { s.toString() } catch(e: Exception) {} }
}
private fun case_migrated_finally_nested_try_generic_lambda() { println(genericLambdaNestedTryFinally("OK") { it }) }

fun <R> genericLambdaIdentity(s: R, a: (R) -> R): R {
    return a(s)
}
fun <T, R> genericLambdaConvert(s: R, a: (R) -> T): T {
    return a(s)
}
private fun case_migrated_generic_identity_lambda_arguments() {
    println(genericLambdaIdentity("OK") { it })
    val x = "var-OK"
    println(genericLambdaIdentity(x) { it })
    println(genericLambdaIdentity(5) { it })
    println(genericLambdaConvert("OK2") { it })
}

fun <T> genericLambdaFunctionValueIdentity(x: T): T = x
fun <T, R> genericLambdaApplyFunctionValue(s: R, a: (R) -> T) = a(s)
fun <R> genericLambdaApplyIdentityFunctionValue(s: R, a: (R) -> R) = a(s)
private fun case_migrated_generic_higher_order_function_values() {
    println(genericLambdaApplyFunctionValue("OK", { it }))
    println(genericLambdaApplyFunctionValue("OK", { x -> x + "!" }))
    println(genericLambdaApplyFunctionValue("OK", ::genericLambdaFunctionValueIdentity))
    println(genericLambdaApplyIdentityFunctionValue("SAME", { it }))
    println(genericLambdaApplyIdentityFunctionValue("REF", ::genericLambdaFunctionValueIdentity))
}

fun <T> T.genericLambdaCompanionExtension(E: (y: T) -> String): Boolean = E(this).isEmpty()

fun genericLambdaUseStringCompanion() = (String).genericLambdaCompanionExtension { v -> "" }

private fun case_migrated_generic_companion_extension_lambda() {
    println(genericLambdaUseStringCompanion())
}

private fun casePairStringFirstProperty() {
    val pair = Pair("left", "right")
    println(pair.first)
}

private fun caseGenericFunctionValuePairFieldString() {
    val block: (String) -> Unit = { p -> print("val=$p;") }
    val pair = Pair(block, "hello")
    genericStoredFunction1InvokeFromPair<String>(pair)
    println("done")
}

fun <T1> genericStoredFunction2InvokeFromPair(pair: Pair<(T1) -> Unit, T1>) {
    val f = pair.first
    f(pair.second)
}

private fun caseGenericFunctionValuePairFieldInt() {
    val block: (Int) -> Unit = { p -> print("val=$p;") }
    val pair = Pair(block, 42)
    genericStoredFunction2InvokeFromPair<Int>(pair)
    println("done")
}

fun <T1> genericStoredFunction3InvokeFromTriple(t: Triple<(T1) -> Unit, T1, Int>) {
    val f = t.first
    f(t.second)
}

private fun caseGenericFunctionValueTripleField() {
    val block: (String) -> Unit = { p -> print("val=$p;") }
    val t = Triple(block, "triple-hello", 7)
    genericStoredFunction3InvokeFromTriple<String>(t)
    println("done")
}

class GenericStoredFunction4Box<T>(val value: T)

private fun caseGenericFunctionValueUserDefinedClassField() {
    val block: (String) -> Unit = { p -> print("val=$p;") }
    val box: GenericStoredFunction4Box<(String) -> Unit> = GenericStoredFunction4Box(block)
    val f = box.value
    f("direct-call")
    println("done")
}

class GenericStoredFunction5Box<T>(val value: T)

fun <T1> genericStoredFunction5InvokeFromBox(box: GenericStoredFunction5Box<(T1) -> Unit>, arg: T1) {
    val function = box.value
    function(arg)
}

private fun caseNestedGenericFunctionTypeConstraint() {
    val block: (String) -> Unit = { value -> print("val=$value;") }
    val box = GenericStoredFunction5Box<(String) -> Unit>(block)
    genericStoredFunction5InvokeFromBox<String>(box, "explicit")
    genericStoredFunction5InvokeFromBox(box, "inferred")
    println("done")
}

private fun caseGenericFunctionValueListOf() {
    val block: (String) -> Unit = { p -> print("val=$p;") }
    val list = listOf(block)
    list[0]("list-hello")
    println("done")
}

private fun caseGenericFunctionValueSetOf() {
    val block: (String) -> Unit = { p -> print("val=$p;") }
    val s = setOf(block)
    s.first()("set-hello")
    println("done")
}

private fun caseGenericFunctionValueListOfMultipleElements() {
    val blockA: (String) -> Unit = { p -> print("A=$p;") }
    val blockB: (String) -> Unit = { p -> print("B=$p;") }
    val list = listOf(blockA, blockB)
    list[0]("x")
    list[1]("y")
    println("done")
}

private fun caseGenericFunctionValueArrayOf() {
    val block: (String) -> Unit = { p -> print("val=$p;") }
    val arr = arrayOf(block)
    arr[0]("array-hello")
    println("done")
}

private fun caseArrayOfOrdinaryElements() {
    val arr = arrayOf(1, 2, 3)
    println(arr[0] + arr[1] + arr[2])
    val strs = arrayOf("a", "b", "c")
    println(strs.joinToString(","))
}

private fun caseGenericFunctionValueMutableListAdd() {
    val block: (String) -> Unit = { p -> print("val=$p;") }
    val l = mutableListOf<(String) -> Unit>()
    l.add(block)
    l[0]("mutlist-hello")
    println("done")
}

fun caseVarargUpcast(): String {
    val values = copyValues<Any?>(1, null, "x")
    return values.joinToString("|") { it?.toString() ?: "null" }
}

fun caseElvisGenericInference(): String {
    val branch = InferenceBranch()
    return if (branch.parent() === branch && branch.explicitParent() === branch && branch.directParent() == null) {
        "OK"
    } else {
        "fail"
    }
}

fun <T : Any?> nullableDefaultElvisSomeFunc(a: T, arg: T? = null): T = arg ?: a

fun nullableDefaultElvisBox(): String {
    var key: String? = null
    key = nullableDefaultElvisSomeFunc("a")
    if (key != "a") return "FAIL1"
    key = nullableDefaultElvisSomeFunc("a", "b")
    if (key != "b") return "FAIL2"

    var key1: Int? = null
    key1 = nullableDefaultElvisSomeFunc(42)
    if (key1 != 42) return "FAIL3"
    key1 = nullableDefaultElvisSomeFunc(42, 24)
    if (key1 != 24) return "FAIL3"
    return "OK"
}

private fun caseMigratedNullableGenericDefaultElvis() {
    println(nullableDefaultElvisBox())
}

inline fun <reified T> forwardedEmpty(): Array<T> = arrayOf<T>()

inline fun <reified T> capturedEmpty(): Array<T> {
    val supplier = { forwardedEmpty<T>() }
    return supplier()
}

inline fun <reified T> T.receiverEmpty(): Array<T> = arrayOf<T>()
inline fun <reified U> typedEmpty(value: U & Any): Array<*> = value.receiverEmpty()
fun <U> erasedEmpty(value: U & Any): Array<*> = value.receiverEmpty()

fun forwardedStrings(vararg values: String): Int = values.size
fun forwardedNested(vararg values: Array<String>): Int = values.size

fun forwardingStatus(action: () -> Any?): String = try {
    action()
    "OK"
} catch (_: IllegalArgumentException) {
    "IAE"
}

fun caseReifiedComponentForwarding() {
    println("[reified_component_forwarding]")
    val strings = ::forwardedStrings
    println("captured:" + strings.callBy(mapOf(strings.parameters[0] to capturedEmpty<String>())))
    println("intersection:" + strings.callBy(mapOf(strings.parameters[0] to typedEmpty<String>("x"))))
    println("erased:" + forwardingStatus {
        strings.callBy(mapOf(strings.parameters[0] to erasedEmpty<String>("x")))
    })
    val nested = ::forwardedNested
    println("captured-nested:" + nested.callBy(mapOf(nested.parameters[0] to capturedEmpty<Array<String>>())))
}

inline val <reified T> T.kind: (Any) -> Boolean get() = { it is T }
inline fun <reified U> readKind(value: U): Boolean = value.kind(1)
private fun caseReifiedExtensionPropertyGetter() {
    println(readKind(1))
    println(readKind("not an Int"))
    println(readKind<Number>(7))
}

class V {
    fun target(x: String = "x", y: String = "y", z: String = "z") = x + y + z
}

fun captureOne(f: (V, String, String) -> String): Any = f
fun captureAll(f: (V) -> String): Any = f
fun captureFull(f: (V, String, String, String) -> String): Any = f

fun caseAdaptedDefaultArgumentReferenceEquality() {
    println("[adapted_default_argument_reference_equality]")
    println(captureOne(V::target) == captureOne(V::target))
    println(captureAll(V::target) == captureAll(V::target))
    println(captureFull(V::target) == captureFull(V::target))
}

class GBox<T>(val v: T)

fun <T> gid(v: T): T = v
fun <T, U> gpair(a: T, b: U): Pair<T, U> = Pair(a, b)
fun id2(v: Int): Int = v + 1

fun caseGenericCallableReferenceMetadata() {
    println("[generic_callable_reference_metadata]")
    // KUU-3863: a generic callable reference stored as KFunctionN must keep
    // its KCallable metadata so .name resolves instead of crashing on
    // vtable/itable dispatch.
    val g: KFunction1<Int, Int> = ::gid
    println(g.name)
    println(g(5))
    val g2: KFunction1<Int, Int> = ::gid
    println(g == g2)
    val p: KFunction2<String, Int, Pair<String, Int>> = ::gpair
    println(p.name)
    println(p("a", 1).second)
    val h: KFunction1<Int, Int> = ::id2
    println(h.name)
    println(h(5))
    // Generic constructor reference: invocation must not crash either.
    val ctor: KFunction1<Int, GBox<Int>> = ::GBox
    println(ctor(7).v)
}

// Preserves source regression definitely_nonnull_type_parameter_cast.kt.
fun <T> id(value: T): T & Any = value as (T & Any)

var evaluations = 0

fun <T> produce(value: T): T {
    evaluations++
    return value
}

fun <T : CharSequence?> castWithUpperBound(value: T): T & Any = produce(value) as (T & Any)

fun case_codegen_definitely_nonnull_type_parameter_cast() {
    println(id(42))
    println(id("OK"))
    println(try { id<String?>(null); "NO_THROW" } catch (e: NullPointerException) { "NPE" })

    evaluations = 0
    println(castWithUpperBound<String?>("OK"))
    println("evaluations:$evaluations")

    evaluations = 0
    println(try { castWithUpperBound<String?>(null); "NO_THROW" } catch (e: NullPointerException) { "NPE" })
    println("evaluations:$evaluations")
}

// Preserves source regression kuu_3171_nullable_generic_as_cast.kt.
// KUU-3171 / KUU-3743: check an erased result at its consuming type.
private fun <T> Any?.uncheckedCast(): T = this as T
private fun <T> foo(): T = Any() as T

private class Marker {
    override fun toString(): String = "marker"
}

fun case_codegen_kuu_3171_nullable_generic_as_cast() {
    try {
        println(Marker().uncheckedCast<Int?>())
    } catch (e: ClassCastException) {
        println("OK")
    }

    try {
        println(foo<String>().length)
    } catch (e: ClassCastException) {
        println("OK")
    }

    println(42.uncheckedCast<Int?>())
}

// Preserves source regression null_as_generic_type_parameter.kt.
// KUU-3785: a JVM checkcast never rejects null, so `null as T` to an
// unbounded type parameter returns the null sentinel instead of throwing.
// Parameters with a non-null upper bound still NPE on the erasure's
// null assertion, matching JVM.
@Suppress("UNCHECKED_CAST")
fun <T> uncheckedCastNull(): T = null as T

@Suppress("UNCHECKED_CAST")
fun <T : Any> uncheckedCastNullBounded(): T = null as T

interface Iface

@Suppress("UNCHECKED_CAST")
fun <T : Iface> uncheckedCastNullIface(): T = null as T

fun case_codegen_null_as_generic_type_parameter() {
    val a: Int? = uncheckedCastNull<Int>()
    println("int:" + if (a == null) "OK" else "FAIL:$a")
    val b: String? = uncheckedCastNull<String>()
    println("str:" + if (b == null) "OK" else "FAIL:$b")
    try {
        uncheckedCastNullBounded<Any>()
        println("bounded:no-throw")
    } catch (e: NullPointerException) {
        println("bounded:NPE")
    } catch (e: Throwable) {
        println("bounded:other")
    }
    try {
        uncheckedCastNullIface<Iface>()
        println("iface:no-throw")
    } catch (e: NullPointerException) {
        println("iface:NPE")
    } catch (e: Throwable) {
        println("iface:other")
    }
}

class NullChecks<T> {
    fun equal(value: T): Boolean = value == null
    fun unequal(value: T): Boolean = value != null
    fun identical(value: T): Boolean = null === value
    fun distinct(value: T): Boolean = null !== value
}
private class NominalFunctionIncrement : Function1<Int, Int> {
    override fun invoke(value: Int): Int = value + 1
}

private class NominalFunctionConstant : Function0<Int> {
    override fun invoke(): Int = 42
    fun callSelf(): Int = this()
}

private fun caseFunctionNominalTypeDispatch() {
    val simple: Function1<Int, Int> = { it + 1 }
    val qualified: kotlin.Function1<Int, Int> = simple
    val implementation: Function1<Int, Int> = NominalFunctionIncrement()
    println(simple(1))
    println(qualified(2))
    println(implementation(3))
    println(NominalFunctionConstant().callSelf())
}

private fun caseGenericNullComparisonsRespectNullableTypeArguments() {
    val checks = NullChecks<Long?>()
    println(checks.equal(null))
    println(checks.unequal(null))
    println(checks.identical(null))
    println(checks.distinct(null))
    println(checks.equal(Long.MIN_VALUE))
    println(checks.unequal(Long.MIN_VALUE))
    println(checks.identical(Long.MIN_VALUE))
    println(checks.distinct(Long.MIN_VALUE))
    println(NullChecks<String?>().equal(null))
    println(NullChecks<String?>().equal("a"))
}

// KUU-1269: primitive varargs must retain array storage and resolve contains.
// KUU-1281: non-empty asList value boxing is tracked separately; check its size.
private fun probeBoolean(vararg xs: Boolean) {
    println(xs.contains(true))
    println(xs.contains(false))
    println(true in xs)
    println(xs.toList())
    if (xs.isEmpty()) println(xs.asList()) else println(xs.asList().size)
    println(xs.toMutableList())
}

private fun probeByte(vararg xs: Byte) {
    println(xs.contains(1.toByte()))
    println(xs.contains(2.toByte()))
    println(1.toByte() in xs)
    println(xs.toList())
    if (xs.isEmpty()) println(xs.asList()) else println(xs.asList().size)
    println(xs.toMutableList())
}

private fun probeChar(vararg xs: Char) {
    println(xs.contains('a'))
    println(xs.contains('b'))
    println('a' in xs)
    println(xs.toList())
    if (xs.isEmpty()) println(xs.asList()) else println(xs.asList().size)
    println(xs.toMutableList())
}

private fun probeDouble(vararg xs: Double) {
    println(xs.toList())
    if (xs.isEmpty()) println(xs.asList()) else println(xs.asList().size)
    println(xs.toMutableList())
}

private fun probeFloat(vararg xs: Float) {
    println(xs.toList())
    if (xs.isEmpty()) println(xs.asList()) else println(xs.asList().size)
    println(xs.toMutableList())
}

private fun probeInt(vararg xs: Int) {
    println(xs.contains(1))
    println(xs.contains(2))
    println(1 in xs)
    println(xs.toList())
    if (xs.isEmpty()) println(xs.asList()) else println(xs.asList().size)
    println(xs.toMutableList())
}

private fun probeLong(vararg xs: Long) {
    println(xs.contains(1L))
    println(xs.contains(2L))
    println(1L in xs)
    println(xs.toList())
    if (xs.isEmpty()) println(xs.asList()) else println(xs.asList().size)
    println(xs.toMutableList())
}

private fun probeShort(vararg xs: Short) {
    println(xs.contains(1.toShort()))
    println(xs.contains(2.toShort()))
    println(1.toShort() in xs)
    println(xs.toList())
    if (xs.isEmpty()) println(xs.asList()) else println(xs.asList().size)
    println(xs.toMutableList())
}

private fun defaulted(vararg xs: Int, prefix: Int = 7) {
    println(prefix)
    println(xs.toList())
}

private fun references(vararg xs: String) {
    println(xs.contains("a"))
    println(xs.toList())
}

private fun findsLast(vararg xs: Int) = xs.contains(9)

private fun casePrimitiveVarargContainsAndLists() {
    probeBoolean()
    probeBoolean(*booleanArrayOf())
    probeBoolean(true)
    probeBoolean(*booleanArrayOf(true))
    probeByte()
    probeByte(*byteArrayOf())
    probeByte(1.toByte())
    probeByte(*byteArrayOf(1))
    probeChar()
    probeChar(*charArrayOf())
    probeChar('a')
    probeChar(*charArrayOf('a'))
    probeDouble()
    probeDouble(*doubleArrayOf())
    probeDouble(1.5)
    probeDouble(*doubleArrayOf(1.5))
    probeFloat()
    probeFloat(*floatArrayOf())
    probeFloat(1.5f)
    probeFloat(*floatArrayOf(1.5f))
    probeInt()
    probeInt(*intArrayOf())
    probeInt(1)
    probeInt(*intArrayOf(1))
    probeLong()
    probeLong(*longArrayOf())
    probeLong(1L)
    probeLong(*longArrayOf(1L))
    probeShort()
    probeShort(*shortArrayOf())
    probeShort(1.toShort())
    probeShort(*shortArrayOf(1))
    println(findsLast(1, 9))
    println(findsLast(1, 2))
    defaulted()
    defaulted(1)
    references()
    references("a")
    println(intArrayOf(1).contains(1))
    println(intArrayOf().toList())
}

private tailrec fun <T> collectTailrecVararg(vararg items: String, fn: (String) -> T): T = when (items.size) {
    0 -> fn("")
    else -> collectTailrecVararg(*items.drop(1).toTypedArray()) { s -> fn(items.first() + s) }
}

private tailrec fun firstOnly(vararg items: String, fn: (String) -> String): String = when (items.size) {
    0 -> fn("")
    else -> firstOnly(*items.drop(1).toTypedArray()) { fn(items.first()) }
}

private tailrec fun nest(n: Int, fn: (String) -> String): String {
    if (n == 0) {
        return fn("")
    }
    return nest(n - 1) { s -> fn("x" + s) }
}

private fun caseTailrecVarargSpreadLambda() {
    println(collectTailrecVararg("a", "b", "c", "d", "e") { it })
    println(firstOnly("a", "b", "c") { "seed:" + it })
    println(nest(3) { "base:" + it })
}

class LocalVarargReceiver {
    fun f() {
        fun va(vararg a: String): Array<out String> = a
        println(va("x", "y").size)
    }
}
private class Context; class Extended
@OptIn(kotlin.ExperimentalContextParameters::class)
private class Containing {
    context(_: Context) fun Extended.foo(obj: Any? = null) {}
}
@OptIn(kotlin.ExperimentalContextParameters::class)
private fun <A, R> withNamedContextFixture(ctx: A, block: context(A) () -> R): R = block(ctx)

@OptIn(kotlin.ExperimentalContextParameters::class)
context(a: Int)
private fun namedContextFixtureRead() = a

@OptIn(kotlin.ExperimentalContextParameters::class)
private fun caseNamedContextFunctionParameter() {
    println(withNamedContextFixture(3) { namedContextFixtureRead() })
}

private open class ContextSamFixtureReceiver { fun foo(s: String) = s }
@OptIn(kotlin.ExperimentalContextParameters::class)
context(ctx: T)
private fun <T> contextSamFixtureGet(): T = ctx
@OptIn(kotlin.ExperimentalContextParameters::class)
private fun interface ContextSamFixture { context(i: ContextSamFixtureReceiver) fun accept(s: String): String }
@OptIn(kotlin.ExperimentalContextParameters::class)
private val contextSamFixture = ContextSamFixture { s: String -> contextSamFixtureGet<ContextSamFixtureReceiver>().foo(s) }
@OptIn(kotlin.ExperimentalContextParameters::class)
context(i: ContextSamFixtureReceiver)
private fun invokeContextSamFixture() { println(contextSamFixture.accept("OK")) }
private fun <T, R> withContextSamFixtureValue(value: T, block: T.() -> R): R = block(value)
@OptIn(kotlin.ExperimentalContextParameters::class)
private fun caseContextParameterSamLambda() { withContextSamFixtureValue(ContextSamFixtureReceiver()) { invokeContextSamFixture() } }

@OptIn(kotlin.ExperimentalContextParameters::class)
private fun caseContextualMemberExtensionDefault() {
    with(Containing()) { with(Context()) { Extended().foo(); println("OK") } }
}

private class ContextualIncrementValue(var i: Int)
@OptIn(kotlin.ExperimentalContextParameters::class)
context(c: Int)
private operator fun ContextualIncrementValue.inc() = ContextualIncrementValue(i + 1)
@OptIn(kotlin.ExperimentalContextParameters::class)
private fun caseContextualPostfixIncrement() {
    var b = ContextualIncrementValue(0)
    with(9) { b++ }
    println(b.i)
}

@OptIn(kotlin.ExperimentalContextParameters::class)
context(u: Unit, s: String)
private suspend fun Int.renderSuspendContextOperands(): String = "${this},${u},${s}"

private fun startContextualExtension(c: suspend () -> Unit) {
    c.startCoroutine(object : Continuation<Unit> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Unit>) {
            result.getOrThrow()
        }
    })
}

@OptIn(kotlin.ExperimentalContextParameters::class)
private fun caseSecondContextSuspendExtension() {
    var result = "fail"
    startContextualExtension { with(Unit) { with("foo") { result = 42.renderSuspendContextOperands() } } }
    println(result)
}

private fun caseLocalFunctionVarargArrays() {
    LocalVarargReceiver().f()
    fun va(vararg a: String): Array<out String> = a
    println(va("x", "y").size)
}

fun interface Converter {
    fun convert(value: Boolean): String
}

private fun caseBooleanToStringSamReferenceUsesBooleanReceiver() {
    val converter = Converter(Boolean::toString)
    println(converter.convert(true))
    println(converter.convert(false))
}

class C { fun t() = 1 }
private fun caseBoundMemberFunctionReferenceWithTemporaryReceiverLinks() {
    val r = C()::t
    println(r())
}

fun String.tag(): String = "ext:$this"

private fun caseCapturedExtensionFunctionReferenceMaterializesWithItsTargetName() {
    val ref = with("s") { ::tag }
    println(ref.name)
    println(ref.call())
}

private interface MaskBoundaryValueInterface {
    fun f(
        i1: Long = 1, i2: Long = 2, i3: Long = 3, i4: Long = 4,
        i5: Long = 5, i6: Long = 6, i7: Long = 7, i8: Long = 8,
        i9: Long = 9, i10: Long = 10, i11: Long = 11, i12: Long = 12,
        i13: Long = 13, i14: Long = 14, i15: Long = 15, i16: Long = 16,
        i17: Long = 17, i18: Long = 18, i19: Long = 19, i20: Long = 20,
        i21: Long = 21, i22: Long = 22, i23: Long = 23, i24: Long = 24,
        i25: Long = 25, i26: Long = 26, i27: Long = 27, i28: Long = 28,
        i29: Long = 29, i30: Long = 30, i31: Long = 31, i32: Long = 32,
        i33: Long = 33,
    ): Long

    fun g(
        i1: Long = 1, i2: Long = 2, i3: Long = 3, i4: Long = 4,
        i5: Long = 5, i6: Long = 6, i7: Long = 7, i8: Long = 8,
        i9: Long = 9, i10: Long = 10, i11: Long = 11, i12: Long = 12,
        i13: Long = 13, i14: Long = 14, i15: Long = 15, i16: Long = 16,
        i17: Long = 17, i18: Long = 18, i19: Long = 19, i20: Long = 20,
        i21: Long = 21, i22: Long = 22, i23: Long = 23, i24: Long = 24,
        i25: Long = 25, i26: Long = 26, i27: Long = 27, i28: Long = 28,
        i29: Long = 29, i30: Long = 30, i31: Long = 31, i32: Long = 32,
    ): Long
}

@JvmInline
private value class MaskBoundaryValue(val x: Long) : MaskBoundaryValueInterface {
    override fun f(
        i1: Long, i2: Long, i3: Long, i4: Long,
        i5: Long, i6: Long, i7: Long, i8: Long,
        i9: Long, i10: Long, i11: Long, i12: Long,
        i13: Long, i14: Long, i15: Long, i16: Long,
        i17: Long, i18: Long, i19: Long, i20: Long,
        i21: Long, i22: Long, i23: Long, i24: Long,
        i25: Long, i26: Long, i27: Long, i28: Long,
        i29: Long, i30: Long, i31: Long, i32: Long,
        i33: Long,
    ) =
        i1 + i2 + i3 + i4 + i5 + i6 + i7 + i8 +
        i9 + i10 + i11 + i12 + i13 + i14 + i15 + i16 +
        i17 + i18 + i19 + i20 + i21 + i22 + i23 + i24 +
        i25 + i26 + i27 + i28 + i29 + i30 + i31 + i32 +
        i33
    override fun g(
        i1: Long, i2: Long, i3: Long, i4: Long,
        i5: Long, i6: Long, i7: Long, i8: Long,
        i9: Long, i10: Long, i11: Long, i12: Long,
        i13: Long, i14: Long, i15: Long, i16: Long,
        i17: Long, i18: Long, i19: Long, i20: Long,
        i21: Long, i22: Long, i23: Long, i24: Long,
        i25: Long, i26: Long, i27: Long, i28: Long,
        i29: Long, i30: Long, i31: Long, i32: Long,
    ) =
        i1 + i2 + i3 + i4 + i5 + i6 + i7 + i8 +
        i9 + i10 + i11 + i12 + i13 + i14 + i15 + i16 +
        i17 + i18 + i19 + i20 + i21 + i22 + i23 + i24 +
        i25 + i26 + i27 + i28 + i29 + i30 + i31 + i32
}

private fun caseValueClassInterfaceDefaultsAcrossMarkerBit() {
    require(MaskBoundaryValue(2).f() == (1..33).sum().toLong()) {
        "${MaskBoundaryValue(2).f()} != ${(1..33).sum()}"
    }
    require(MaskBoundaryValue(2).g() == (1..32).sum().toLong()) {
        "${MaskBoundaryValue(2).g()} != ${(1..32).sum()}"
    }
    println("OK")
}

private interface MaskBoundaryClassInterface {
    fun h(
        i1: Long = 1, i2: Long = 2, i3: Long = 3, i4: Long = 4,
        i5: Long = 5, i6: Long = 6, i7: Long = 7, i8: Long = 8,
        i9: Long = 9, i10: Long = 10, i11: Long = 11, i12: Long = 12,
        i13: Long = 13, i14: Long = 14, i15: Long = 15, i16: Long = 16,
        i17: Long = 17, i18: Long = 18, i19: Long = 19, i20: Long = 20,
        i21: Long = 21, i22: Long = 22, i23: Long = 23, i24: Long = 24,
        i25: Long = 25, i26: Long = 26, i27: Long = 27, i28: Long = 28,
        i29: Long = 29, i30: Long = 30, i31: Long = 31,
    ): Long
}

private class MaskBoundaryClass(val x: Long) : MaskBoundaryClassInterface {
    override fun h(
        i1: Long, i2: Long, i3: Long, i4: Long,
        i5: Long, i6: Long, i7: Long, i8: Long,
        i9: Long, i10: Long, i11: Long, i12: Long,
        i13: Long, i14: Long, i15: Long, i16: Long,
        i17: Long, i18: Long, i19: Long, i20: Long,
        i21: Long, i22: Long, i23: Long, i24: Long,
        i25: Long, i26: Long, i27: Long, i28: Long,
        i29: Long, i30: Long, i31: Long,
    ) =
        i1 + i2 + i3 + i4 + i5 + i6 + i7 + i8 +
        i9 + i10 + i11 + i12 + i13 + i14 + i15 + i16 +
        i17 + i18 + i19 + i20 + i21 + i22 + i23 + i24 +
        i25 + i26 + i27 + i28 + i29 + i30 + i31
}

private fun caseClassInterfaceDefaultsAcrossMarkerBit() {
    println(MaskBoundaryClass(2).h())
    println(MaskBoundaryClass(2).h(i31 = 1000))
}

private fun Char.beforeMaskBoundary(
    p1: Int = 1, p2: Int = 2, p3: Int = 3, p4: Int = 4,
    p5: Int = 5, p6: Int = 6, p7: Int = 7, p8: Int = 8,
    p9: Int = 9, p10: Int = 10, p11: Int = 11, p12: Int = 12,
    p13: Int = 13, p14: Int = 14, p15: Int = 15, p16: Int = 16,
    p17: Int = 17, p18: Int = 18, p19: Int = 19, p20: Int = 20,
    p21: Int = 21, p22: Int = 22, p23: Int = 23, p24: Int = 24,
    p25: Int = 25, p26: Int = 26, p27: Int = 27, p28: Int = 28,
    p29: Int = 29, p30: Int = 30, p31: Int = 31, p32: Int = 32,
    p33: Int = 33, p34: Int = 34, p35: Int = 35, p36: Int = 36,
    p37: Int = 37, p38: Int = 38, p39: Int = 39, p40: Int = 40,
    p41: Int = 41, p42: Int = 42, p43: Int = 43, p44: Int = 44,
    p45: Int = 45, p46: Int = 46, p47: Int = 47, p48: Int = 48,
    p49: Int = 49, p50: Int = 50, p51: Int = 51, p52: Int = 52,
    p53: Int = 53, p54: Int = 54, p55: Int = 55, p56: Int = 56,
    p57: Int = 57, p58: Int = 58, p59: Int = 59, p60: Int = 60,
    p61: Int = 61, p62: Int = 62, p63: Int = 63, p64: Int = 64,
): Int = p64
private fun Char.afterMaskBoundary(
    p1: Int = 1, p2: Int = 2, p3: Int = 3, p4: Int = 4,
    p5: Int = 5, p6: Int = 6, p7: Int = 7, p8: Int = 8,
    p9: Int = 9, p10: Int = 10, p11: Int = 11, p12: Int = 12,
    p13: Int = 13, p14: Int = 14, p15: Int = 15, p16: Int = 16,
    p17: Int = 17, p18: Int = 18, p19: Int = 19, p20: Int = 20,
    p21: Int = 21, p22: Int = 22, p23: Int = 23, p24: Int = 24,
    p25: Int = 25, p26: Int = 26, p27: Int = 27, p28: Int = 28,
    p29: Int = 29, p30: Int = 30, p31: Int = 31, p32: Int = 32,
    p33: Int = 33, p34: Int = 34, p35: Int = 35, p36: Int = 36,
    p37: Int = 37, p38: Int = 38, p39: Int = 39, p40: Int = 40,
    p41: Int = 41, p42: Int = 42, p43: Int = 43, p44: Int = 44,
    p45: Int = 45, p46: Int = 46, p47: Int = 47, p48: Int = 48,
    p49: Int = 49, p50: Int = 50, p51: Int = 51, p52: Int = 52,
    p53: Int = 53, p54: Int = 54, p55: Int = 55, p56: Int = 56,
    p57: Int = 57, p58: Int = 58, p59: Int = 59, p60: Int = 60,
    p61: Int = 61, p62: Int = 62, p63: Int = 63, p64: Int = 64,
    p65: Int = 65, p66: Int = 66, p67: Int = 67, p68: Int = 68,
    p69: Int = 69, p70: Int = 70,
): Int = p65 * 100 + p70

private fun caseDefaultArgumentsAcrossMaskWords() {
    println('x'.beforeMaskBoundary())
    println('x'.afterMaskBoundary())
}

data class WithDefault(val value: String = "fallback")
class WithRequiredAndDefault(val required: String, val suffix: String = "!")

private fun caseConstructorParametersAndCallByDefaults() {
    val constructor = WithDefault::class.constructors.single()
    println(constructor.parameters.size)
    val parameter = constructor.parameters.single()
    println(parameter.name)
    println(parameter.isOptional)
    println((constructor.callBy(emptyMap()) as WithDefault).value)

    val mixed = WithRequiredAndDefault::class.constructors.single()
    val instance = mixed.callBy(mapOf(mixed.parameters[0] to "given")) as WithRequiredAndDefault
    println(instance.required + instance.suffix)
}

data class Point(val name: String, var age: Int)
data class Single(val e: Int)
class Regular(val x: Int) {
    fun f(): Int = x
}

private fun caseDataClassCopyAppearsInClassMembers() {
    println(Point::class.members.map { it.name }.sorted())
    println(Single::class.members.map { it.name }.sorted())
    println(Regular::class.members.map { it.name }.sorted())
    println(Point::class.members.first { it.name == "copy" }.returnType)
}

fun add(a: Int, b: Int) = a + b
private fun hidden() = 1
suspend fun suspended() = 2
private fun caseFunctionReferenceCallableMembers() {
    val r = ::add
    println(r.parameters.size)
    println(r.callBy(mapOf(r.parameters[0] to 1, r.parameters[1] to 2)))
    println(r.returnType)
    println(r.isSuspend)
    println(r.annotations)
    println(r.visibility)
    val callable: KCallable<Int> = r
    println(callable.parameters.size)
    println(callable.callBy(mapOf(callable.parameters[1] to 4, callable.parameters[0] to 3)))
    println(callable.returnType)
    println(callable.isSuspend)
    println(callable.annotations)
    println(callable.visibility)
    println(::hidden.visibility)
    println(::suspended.isSuspend)
}

class Box<T>(val t: T)
fun <Q> gen(q: Q): Q = q
private fun caseGenericCallableReferenceConformedToKFunctionNExposesKCallableMembers() {
    val ref: kotlin.reflect.KFunction1<Int, Box<Int>> = ::Box
    println(ref.parameters.size)
    println(ref(7).t)
    println(ref.call(8).t)
    val ref2: kotlin.reflect.KFunction1<Int, Int> = ::gen
    println(ref2.parameters.size)
    println(ref2.name)
    println(ref2(42))
}

fun interface KSupplier<out R> { fun get(): R }

val ks1: (() -> String) -> KSupplier<String> = ::KSupplier
val ks2: (() -> String) -> KSupplier<String> = ::KSupplier

private fun caseIdenticalFunInterfaceConstructorReferencesCompareEqual() {
    println(ks1 == ks2)
    println(ks1.hashCode() == ks2.hashCode())
}

open class Parent<T>(val value: T)
class Child<T>(value: T) : Parent<T>(value)
class ExpectedTypeSameNamedMember {
    val x: Int = 1
    fun x(): String = "OK"
}

private fun caseExpectedTypeSameNamedPropertyAndFunction() {
    val property: KProperty1<ExpectedTypeSameNamedMember, Int> = ExpectedTypeSameNamedMember::x
    val propertyFunction: (ExpectedTypeSameNamedMember) -> Int = ExpectedTypeSameNamedMember::x
    val function: (ExpectedTypeSameNamedMember) -> String = ExpectedTypeSameNamedMember::x
    val value = ExpectedTypeSameNamedMember()
    println(property.get(value))
    println(propertyFunction(value))
    println(function(value))
}

private fun caseInheritedGenericPropertyReferenceReadsStoredValue() {
    val ref = Child<Int>::value
    println(ref.get(Child(42)))
}

private fun casePrimitiveToStringReferencesInSequences() {
    println(listOf(true, false).asSequence().map(Boolean::toString).toList())
    println(listOf('A', 'B').asSequence().map(Char::toString).toList())
}

fun sum(vararg values: Long): Long = values.sum()
fun collect(vararg values: String): Int = values.size

private fun caseVarargKParameterTypesUseCorrespondingArrayTypes() {
    val primitive = ::sum.parameters.single()
    val reference = ::collect.parameters.single()
    println("${primitive.name}:${primitive.type}:${primitive.isVararg}")
    println("${reference.name}:${reference.type}:${reference.isVararg}")
}

abstract class Base(val name: String)
class S : Base("s")

fun forEachNames(vararg items: Base) {
    items.forEach { println(it.name) }
}

fun forEachEmpty(vararg items: Base) {
    items.forEach { }
    println("empty-ok")
}

fun mapNames(vararg items: Base) {
    println(items.map { it.name })
}

fun filterNames(vararg items: Base) {
    items.filter { it.name == "s" }.forEach { println(it.name) }
}

private fun caseReferenceVarargArrayHigherOrderFunctions() {
    forEachNames(S(), S())
    forEachEmpty(S())
    mapNames(S(), S())
    filterNames(S(), S())
}

@JvmInline
value class Meters(val v: Double) {
    override fun toString(): String = "${v}m"
}

@JvmInline
value class Id(val raw: Int) {
    override fun toString(): String = "#$raw"
}

private fun caseValueClassDoubleSurvivesErasedMapAndAnyToString() {
    println(listOf(Meters(1.0)).map { it.v })
    println(listOf(Meters(1.0)).map { it.v + 1 })
    println(listOf(Meters(1.0), Meters(2.0)).map { it.v + 1 })
    println(listOf(Id(2)).map { it.raw + 1 })
    println(listOf(Meters(1.0)).sumOf { it.v })
    println(listOf(Meters(1.0)))
    println(listOf(Id(1)).map { it })
    val any: Any = Id(3)
    println(any.toString())
    println("$any")
    println(Meters(1.0))
    println("${Id(4)}")
}

class UserCallable : KCallable<Int> {
    override val annotations: List<Annotation>
        get() = throw IllegalStateException("user annotations")
    override val name = "user"
    override val parameters = emptyList<KParameter>()
    override val returnType = typeOf<Int>()
    override val typeParameters = emptyList<KTypeParameter>()
    override val visibility = KVisibility.PRIVATE
    override val isFinal = false
    override val isOpen = true
    override val isAbstract = false
    override val isSuspend = false
    override fun call(vararg args: Any?) = 99
    override fun callBy(args: Map<KParameter, Any?>) = 98
}

private fun caseUserCallableImplementationsKeepSourceDispatch() {
    val callable: KCallable<Int> = UserCallable()
    println(callable.call(1))
    println(callable.callBy(emptyMap()))
    println(callable.name)
    println(callable.parameters.size)
    println(callable.isOpen)
    println(callable.visibility)
    try { callable.annotations } catch (e: IllegalStateException) { println(e.message) }
}

// KUU-3345: pass a non-reified unchecked cast through a generic function value.
private fun <T : Any> invokeIt(any: Any, extract: (T) -> String): String {
    @Suppress("UNCHECKED_CAST")
    return extract(any as T)
}

@Suppress("UNCHECKED_CAST")
private fun <T> genericUncheckedCastResult() = 1L as T
private fun caseGenericUncheckedCastNullAssertion() {
    val x: Int = genericUncheckedCastResult()!!
    println(x)
}

private fun <A> genericErasedFold(seed: A, step: (Int, A) -> A): A = step(1, seed)
private fun <A> genericErasedFoldLongFirst(seed: A, step: (Long, A) -> A): A = step(1L, seed)
private fun <A> genericErasedFoldMiddle(seed: A, step: (A, Int, A) -> A): A = step(seed, 2, seed)
// KUU-2065: List.reduce must retain S independently from T : S.
open class ReduceBase(val total: Int)
class ReduceLeaf(total: Int) : ReduceBase(total)

fun ReduceBase.combine(other: ReduceBase): ReduceBase = ReduceBase(total + other.total)

fun userExtension(): String {
    fun List<Int>.reduce(): String = "user"
    return listOf(1).reduce()
}

fun inferred(values: List<ReduceLeaf>): ReduceBase =
    values.reduce<ReduceBase, ReduceLeaf> { acc, item -> item.combine(acc) }

fun explicit(values: List<ReduceLeaf>): ReduceBase =
    values.reduce<ReduceBase, ReduceLeaf> { acc: ReduceBase, item: ReduceLeaf -> item.combine(acc) }

fun iterable(values: Iterable<ReduceLeaf>): ReduceBase =
    values.reduce<ReduceBase, ReduceLeaf> { acc, item -> item.combine(acc) }

fun earlyReturn(values: List<Int>): Int {
    values.reduce { acc, item -> if (item == 2) return 42 else acc + item }
    return -1
}

private fun caseListReduceAccumulatorIndependentType() {
    val values = listOf(ReduceLeaf(1), ReduceLeaf(2), ReduceLeaf(3))
    println(inferred(values).total)
    println(explicit(values).total)
    println(iterable(values).total)
    println(values.reduce<ReduceBase, ReduceLeaf>(operation = { acc, item -> item.combine(acc) }).total)
    val operation: (ReduceBase, ReduceLeaf) -> ReduceBase = { acc, item -> item.combine(acc) }
    println(values.reduce(operation).total)
    println(values.reduce<ReduceLeaf, ReduceLeaf> { _, item -> item }.total)
    println(inferred(listOf(ReduceLeaf(7))).total)
    println(listOf(1, 2, 3).reduce { acc, item -> acc + item })
    println(userExtension())
    println(earlyReturn(listOf(1, 2, 3)))
    try {
        inferred(emptyList<ReduceLeaf>())
    } catch (error: UnsupportedOperationException) {
        println(error.message)
    }
}

private fun caseGenericFoldLambdaCheckcastUnbox() {
    println(genericErasedFold(0) { element: Int, accumulator: Long -> accumulator + element })
    println(genericErasedFold(0L) { element: Int, accumulator: Long -> accumulator + element })
    println(genericErasedFold<Long>(0) { element: Int, accumulator: Long -> accumulator + element })
    println(genericErasedFold(0) { element: Int, accumulator: Int -> accumulator + element })
    println(genericErasedFoldLongFirst(0L) { element: Long, accumulator: Long -> accumulator + element })
    println(genericErasedFoldMiddle(0L) { a: Long, e: Int, b: Long -> a + e + b })
}

private fun caseGenericLambdaBridgeCast() {
    println("[generic_lambda_bridge_cast]")
    println(invokeIt<String>("x") { it + "OK" })
}

// KUU-3177: invoking T.() -> R after an unchecked Any as T cast must use the
// lambda's erased bridge so an incompatible receiver fails with ClassCastException.
private interface Bindings {
    val value: String
}

private class StringBindings(override val value: String) : Bindings

private fun <T : Any> invokeExtension(any: Any, extract: T.() -> String): String {
    @Suppress("UNCHECKED_CAST")
    return (any as T).extract()
}

private fun caseGenericExtensionLambdaBridgeCast() {
    println("[generic_extension_lambda_bridge_cast]")
    println(invokeExtension<Bindings>(StringBindings("OK")) { value })
    try {
        invokeExtension<Bindings>("wrong-type") { value }
        println("missing cast failure")
    } catch (_: ClassCastException) {
        println("ClassCastException")
    }
}

class FunctionProperty1Holder(val f: (Int) -> Int)
private fun caseFunctionTypedPropertyInvocation() {
    val h = FunctionProperty1Holder({ x -> if (x > 0) x else -x })
    println(h.f(3))
    println(h.f(-5))
}

class FunctionProperty2Box(val value: (String) -> Unit)
private fun caseFunctionTypedPropertyUnitReturn() {
    val box = FunctionProperty2Box({ s -> println(s) })
    box.value("x")
}

class FunctionProperty3Holder(val f: (Int, Int) -> Int)
private fun caseFunctionTypedPropertyTwoParams() {
    val h = FunctionProperty3Holder({ a, b -> a * 10 + b })
    println(h.f(3, 4))
}

class FunctionProperty4Holder(val f: (Int) -> Int)
private fun caseFunctionTypedPropertyReadThenInvoke() {
    val h = FunctionProperty4Holder({ x -> if (x > 0) x else -x })
    val g = h.f
    println(g(3))
}

class FunctionProperty5Holder {
    private val impl: (Int) -> Int = { x -> x + 1 }
    val f: (Int) -> Int
        get() = impl
}
private fun caseFunctionTypedPropertyGetter() {
    println(FunctionProperty5Holder().f(3))
}

interface FunctionProperty6HasF { val f: (Int) -> Int }
class FunctionProperty6Impl : FunctionProperty6HasF {
    override val f: (Int) -> Int = { x -> x * 2 }
}
private fun caseFunctionTypedInterfaceProperty() {
    val h: FunctionProperty6HasF = FunctionProperty6Impl()
    println(h.f(3))
}

class FunctionProperty8Holder(val f: (Int) -> Int)
private fun caseFunctionTypedPropertySafeCall() {
    val h: FunctionProperty8Holder? = FunctionProperty8Holder({ x -> x + 1 })
    val n: FunctionProperty8Holder? = null
    println(h?.f(3))
    println(n?.f(3))
}

object FunctionProperty9Holder {
    val f: (Int) -> Int = { x -> x + 1 }
}
private fun caseFunctionTypedObjectMember() {
    println(FunctionProperty9Holder.f(3))
    println(FunctionProperty9Holder.f.invoke(3))
}

private fun caseFunctionTypedObjectLiteralProperty() {
    val o = object {
        val f: (Int) -> Int = { x -> x + 1 }
        val g: () -> Int = { 7 }
    }
    println(o.f(3))
    println(o.g())
}

class FunctionProperty11Holder(val f: () -> Int)
private fun caseFunctionTypedPropertyZeroParams() {
    val h = FunctionProperty11Holder({ 42 })
    val n: FunctionProperty11Holder? = FunctionProperty11Holder({ 7 })
    println(h.f())
    println(n?.f())
}

class FunctionProperty12Holder(val f: (Int) -> Int)
private fun caseFunctionTypedPropertyExplicitInvoke() {
    val h = FunctionProperty12Holder({ x -> x + 1 })
    println(h.f.invoke(3))
    val g: (Int) -> Int = { x -> x + 1 }
    println(g.invoke(3))
}

class FunctionProperty13Holder(val f: ((Int) -> Int)?)
private fun caseNullableFunctionTypedPropertyInvoke() {
    val h = FunctionProperty13Holder({ x -> x + 1 })
    println(h.f?.invoke(3))
    val n: FunctionProperty13Holder? = FunctionProperty13Holder({ x -> x + 1 })
    println(n?.f?.invoke(3))
    val e = FunctionProperty13Holder(null)
    println(e.f?.invoke(3))
}

private fun caseNullableFunctionTypedLocalInvoke() {
    val g: ((Int) -> Int)? = { x -> x + 1 }
    println(g?.invoke(3))
    val z: ((Int) -> Int)? = null
    println(z?.invoke(3))
}

private fun numericNamedCallableParameter(x: UInt, toInt: (UInt) -> Int): Int = toInt(x)

private class NumericNamedCallableProperty(val toInt: (UInt) -> Int) {
    fun apply(x: UInt): Int = toInt(x)
}

private fun caseNumericNamedCallableValue() {
    var invocations = 0
    var argumentReads = 0
    val toInt: (UInt) -> Int = { invocations++; 99 }
    fun argument(): UInt { argumentReads++; return 7u }
    println(toInt(argument()))
    println(invocations)
    println(argumentReads)
    println(numericNamedCallableParameter(8u) { 55 })
    println(NumericNamedCallableProperty { 66 }.apply(9u))
    val toLong: (Long) -> Long = { 77L }
    println(toLong(3L))
    fun toShort(x: UInt): Short = 11.toShort()
    println(toShort(10u))
    println(12u.toInt())
    val callback: (UInt) -> Int = { 14 }
    println(callback(13u))
}

private var namedNumericEvaluation = 0

private fun numericNamedArgument(): UInt {
    namedNumericEvaluation = namedNumericEvaluation * 10 + 1
    return 7u
}

private fun numericNamedDefault(): Int {
    namedNumericEvaluation = namedNumericEvaluation * 10 + 2
    return 100
}

private fun toInt(x: UInt, adjust: Int = numericNamedDefault()): Int = adjust
private fun toLong(x: Int, adjust: Long = 100L): Long = adjust
private fun toShort(x: UInt, adjust: Short = 99): Short = adjust
private fun toDouble(x: Long, adjust: Double = 99.0): Double = adjust
private fun toUInt(x: UInt, vararg adjustments: Int): UInt = 42u
private fun toByte(x: Int): Byte = 12.toByte()

private fun caseNumericNamedOrdinaryDefaultedCalls() {
    namedNumericEvaluation = 0
    println(toInt(numericNamedArgument()))
    println(namedNumericEvaluation)
    println(toInt(x = 8u))
    println(namedNumericEvaluation)
    println(toLong(7))
    println(toShort(x = 7u))
    println(toDouble(7L))
    println(toUInt(7u))
    println(toByte(7))
    println(7u.toInt())
    println(7.toLong())
    println("20".toInt(16))
    println("20".toLong(16))
    println(with("20") { toInt(16) })
    println(with("20") { toLong(16) })
}

class UnitReceiver { fun touch() {} }

fun emptyUnit(): Unit? = null
fun presentUnit(): Unit? = Unit
private fun caseBundledNullableUnitValues() {
    var unit: Unit? = null
    println(unit)
    println(emptyUnit())
    println(unit?.toString())
    println(unit ?: Unit)
    val erased: Any? = unit
    println(erased)
    unit = Unit
    println(unit)
    println(unit?.toString())
    println(presentUnit())
    val boxed: Any? = unit
    println(boxed)
    unit = null
    println(unit)
    val absent: UnitReceiver? = null
    val present: UnitReceiver? = UnitReceiver()
    println(absent?.touch())
    println(present?.touch())
    val callback: () -> Unit? = { null }
    println(callback())
    println(typeOf<Unit?>().isMarkedNullable)
    println(typeOf<Unit>().isMarkedNullable)
}

abstract class Acc<T> { abstract fun add(a: T, b: T): T; fun sumAll(xs: List<T>, zero: T): T { var acc = zero; for (x in xs) acc = add(acc, x); return acc } }
private class VtableBridgeUnboxParamsDblAcc : Acc<Double>() { override fun add(a: Double, b: Double) = a + b }
private class VtableBridgeUnboxParamsFltAcc : Acc<Float>() { override fun add(a: Float, b: Float) = a + b }
private class VtableBridgeUnboxParamsChrAcc : Acc<Char>() { override fun add(a: Char, b: Char) = if (a > b) a else b }
private class VtableBridgeUnboxParamsBoolAcc : Acc<Boolean>() { override fun add(a: Boolean, b: Boolean) = a || b }
private fun caseVtableBridgeUnboxParams() {
    println(VtableBridgeUnboxParamsDblAcc().sumAll(listOf(0.5, 0.25), 0.0))
    println(VtableBridgeUnboxParamsFltAcc().sumAll(listOf(0.5f, 0.25f), 0.0f))
    println(VtableBridgeUnboxParamsChrAcc().sumAll(listOf('a', 'z', 'c'), 'a'))
    println(VtableBridgeUnboxParamsBoolAcc().sumAll(listOf(false, true), false))
}

private interface ItableBridgeUnboxParamsOp<T> { fun combine(a: T, b: T): T }
private object ItableBridgeUnboxParamsDblOp : ItableBridgeUnboxParamsOp<Double> { override fun combine(a: Double, b: Double) = a * b }
private interface ItableBridgeUnboxParamsSink<T> { fun accept(x: T) }
private class ItableBridgeUnboxParamsDblSink : ItableBridgeUnboxParamsSink<Double> { var total = 0.0; override fun accept(x: Double) { total += x } }
private class ItableBridgeUnboxParamsBoolSink : ItableBridgeUnboxParamsSink<Boolean> { var v = false; override fun accept(x: Boolean) { v = x } }
private fun <T> itableBridgeUnboxParamsFold(xs: List<T>, z: T, op: ItableBridgeUnboxParamsOp<T>): T { var acc = z; for (x in xs) acc = op.combine(acc, x); return acc }
private fun caseItableBridgeUnboxParams() {
    val op: ItableBridgeUnboxParamsOp<Double> = ItableBridgeUnboxParamsDblOp
    println(op.combine(1.5, 2.0))
    println(itableBridgeUnboxParamsFold(listOf(2.0, 3.0), 1.0, ItableBridgeUnboxParamsDblOp))
    val s: ItableBridgeUnboxParamsSink<Double> = ItableBridgeUnboxParamsDblSink(); s.accept(1.5); s.accept(2.0)
    println((s as ItableBridgeUnboxParamsDblSink).total)
    val b: ItableBridgeUnboxParamsSink<Boolean> = ItableBridgeUnboxParamsBoolSink(); b.accept(true)
    println((b as ItableBridgeUnboxParamsBoolSink).v)
}

private fun lambdaReturnedFromIfExprBodyRetLambda(flag: Boolean): (String) -> String =
    if (flag) ({ s -> s.uppercase() }) else ({ s -> s.lowercase() })
private fun lambdaReturnedFromIfExprBodyPlain(): (String) -> String = { s -> s + "!" }

private fun caseLambdaReturnedFromIfExprBody() {
    println(lambdaReturnedFromIfExprBodyRetLambda(true)("Ab"))
    println(lambdaReturnedFromIfExprBodyRetLambda(false)("Ab"))
    println(lambdaReturnedFromIfExprBodyPlain()("x"))
}

private fun braceLambdaBranchLiteralRetLambda(flag: Boolean): (String) -> String = if (flag) { s -> s.uppercase() } else { s -> s.lowercase() }
private fun braceLambdaBranchLiteralPick(flag: Boolean): (Int) -> Int = when (flag) { true -> { x -> x + 1 }; false -> { x -> x - 1 } }

private fun caseBraceLambdaBranchLiteral() {
    println(braceLambdaBranchLiteralRetLambda(true)("Ab"))
    println(braceLambdaBranchLiteralRetLambda(false)("Ab"))
    println(braceLambdaBranchLiteralPick(true)(10))
    println(braceLambdaBranchLiteralPick(false)(10))
}

private class TopLevelDefaultPayload(val n: Int = 9)
private fun readTopLevelDefault(x: TopLevelDefaultPayload = TopLevelDefaultPayload()): Int = x.n

private fun caseDefaultValueConstructorCall() = readTopLevelDefault()

private class CompanionDefaultPayload(val tag: String) {
    companion object {
        val Def: CompanionDefaultPayload = CompanionDefaultPayload("default")
    }
}
private fun readCompanionDefault(b: CompanionDefaultPayload = CompanionDefaultPayload.Def): String = b.tag

private fun caseDefaultValueCompanionPropertyRead() = readCompanionDefault()

private class MemberDefaultPayload(val n: Int = 9)
private class MemberDefaultHolder {
    fun foo(x: MemberDefaultPayload = MemberDefaultPayload()): Int = x.n
}

private fun caseMemberDefaultValueConstructorCall() = MemberDefaultHolder().foo()

private class PrimaryDefaultPayload(val n: Int = 9)
private class PrimaryDefaultHolder(val payload: PrimaryDefaultPayload = PrimaryDefaultPayload())

private fun casePrimaryCtorDefaultValueConstructorCall() = PrimaryDefaultHolder().payload.n

private class SecondaryDefaultPayload(val n: Int = 9)
private class SecondaryDefaultHolder {
    val payload: SecondaryDefaultPayload
    constructor(x: SecondaryDefaultPayload = SecondaryDefaultPayload()) {
        payload = x
    }
}

private fun caseSecondaryCtorDefaultValueConstructorCall() = SecondaryDefaultHolder().payload.n

private fun readEarlierDefault(a: Int, b: Int = a + 1): Int = a + b

private fun caseDefaultValueReferencesEarlierParameter() = readEarlierDefault(10)

// KUU-3893: a non-reified generic result crosses the call boundary in erased
// form, and Kotlin/JVM claims it (checkcast) only where the substituted type
// is actually required — raw consumers like `!=`/`==`/`===`, `is`/`as`,
// `!!`, `throw`, string templates, and discarded statements never claim,
// while `when` subjects and declared-typed destinations still do.
private interface ErasedClaimProbeI1
private interface ErasedClaimProbeI2
private open class ErasedClaimProbeC {
    override fun toString(): String = "C"
}
private class ErasedClaimProbeCI1I2 : ErasedClaimProbeC(), ErasedClaimProbeI1, ErasedClaimProbeI2 {
    override fun toString(): String = "CI1I2"
}
private class ErasedClaimProbeOtherCI1I2 : ErasedClaimProbeC(), ErasedClaimProbeI1, ErasedClaimProbeI2

private fun <R : ErasedClaimProbeC> Any?.ErasedClaimProbeuncheckedCast(): R where R : ErasedClaimProbeI1, R : ErasedClaimProbeI2 = this as R
private fun <R : ErasedClaimProbeC> Any?.ErasedClaimProbeuncheckedSafeCast(): R? where R : ErasedClaimProbeI1, R : ErasedClaimProbeI2 = this as? R
private fun <T : Throwable> Any?.ErasedClaimProbeuncheckedCastThrowable(): T = this as T
private fun ErasedClaimProbetakeAny(x: Any?): Boolean = x is ErasedClaimProbeCI1I2
private fun <T : ErasedClaimProbeC?> ErasedClaimProbetakeTyped(x: T): Boolean = x is ErasedClaimProbeCI1I2

private fun caseErasedGenericClaimConsumers() {
    // An erased result consumed at Any? survives uncast (heap pollution).
    val raw: Any? = ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>()
    // Equality and identity consume the raw erased value.
    println("ne:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() != null}")
    println("eq-null:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() == null}")
    println("id-eq-self:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() === (ErasedClaimProbeCI1I2() as ErasedClaimProbeC)}")
    println("id-ne-null:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() !== null}")
    println("eq-other:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() == ErasedClaimProbeOtherCI1I2()}")
    // `is` checks the runtime class on the raw value; a same-nominal
    // claim-type check folds to a null check, supertype targets keep a real
    // instanceof, and nullable targets keep `x == null || x instanceof T`.
    println("is-claimed:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() is ErasedClaimProbeOtherCI1I2}")
    println("is-ci:${raw is ErasedClaimProbeCI1I2}")
    println("is-c:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() is ErasedClaimProbeC}")
    println("is-i1:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() is ErasedClaimProbeI1}")
    println("not-is-claimed:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() !is ErasedClaimProbeOtherCI1I2}")
    println("is-claimed-nullable:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() is ErasedClaimProbeOtherCI1I2?}")
    println("is-c-nullable:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() is ErasedClaimProbeC?}")
    println("null-is-nullable:${(null as Any?).ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() is ErasedClaimProbeOtherCI1I2?}")
    // `as`/`as?` run their own cast against the claim type.
    println(try { ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() as ErasedClaimProbeOtherCI1I2; "as-ok" } catch (e: ClassCastException) { "as:CCE" })
    println("safe-as-claimed:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() as? ErasedClaimProbeOtherCI1I2 == null}")
    println("safe-as-c:${(ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>() as? ErasedClaimProbeC) != null}")
    // `!!` asserts null only, then the member call dispatches the raw value.
    println("bang:${(ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>())!!.toString()}")
    // String templates append the raw value.
    println("template:${ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>()}")
    // `throw` consumes the erased value directly.
    println(try { throw (RuntimeException().ErasedClaimProbeuncheckedCastThrowable<AssertionError>()) } catch (e: ClassCastException) { "claim-cce" } catch (e: RuntimeException) { "thrown-re" } catch (e: AssertionError) { "thrown-ae" })
    // A `when` subject still claims into its synthetic typed local.
    println(try { when (ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>()) { is ErasedClaimProbeC -> "when-c"; else -> "when-else" } } catch (e: ClassCastException) { "when:CCE" })
    // Declared-type and erased-parameter consumers still claim.
    println(try { val t: ErasedClaimProbeOtherCI1I2? = ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>(); "typed-ok" } catch (e: ClassCastException) { "typed:CCE" })
    println("typed-arg:${ErasedClaimProbetakeTyped<ErasedClaimProbeOtherCI1I2?>(ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>())}")
    println("any-arg:${ErasedClaimProbetakeAny(ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedSafeCast<ErasedClaimProbeOtherCI1I2>())}")
    println("raw-is-ci:${raw is ErasedClaimProbeCI1I2}")
    println("raw-ne:${raw != null}")
    // Discarded statements do not claim.
    ErasedClaimProbeCI1I2().ErasedClaimProbeuncheckedCast<ErasedClaimProbeOtherCI1I2>()
    println("stmt-ok")
}

// KUU-4594: a `List<Int>` heap-polluted into `List<String>` through an
// unchecked generic cast must throw ClassCastException when an element is read
// through a typed member call (`[0]` / `get`) or claimed by the for-loop
// iterator as String — not silently print `null`. Valid generic reads and
// primitive-element iteration must keep working.
private fun caseErasedGenericMemberResultClaim() {
    val li: Any = listOf(1, 2, 3)
    @Suppress("UNCHECKED_CAST")
    val unchecked = li as List<String>

    println("size:${unchecked.size}")
    println("index:" + try { val s: String = unchecked[0]; "ok:$s" } catch (e: ClassCastException) { "CCE" })
    println("get:" + try { val s: String = unchecked.get(0); "ok:$s" } catch (e: ClassCastException) { "CCE" })
    println("iter:" + try { var acc = ""; for (s in unchecked) { acc += s }; "ok:$acc" } catch (e: ClassCastException) { "CCE" })

    // Valid String lists keep working through the same paths.
    val ok: Any = listOf("a", "b")
    @Suppress("UNCHECKED_CAST")
    val checked = ok as List<String>
    println("valid-index:${checked[0]}")
    println("valid-get:${checked.get(1)}")
    println("valid-iter:" + try { var acc = ""; for (s in checked) { acc += s }; "ok:$acc" } catch (e: ClassCastException) { "CCE" })

    // Primitive element iteration is unaffected by the reference-type claim.
    var sum = 0
    for (i in listOf(1, 2, 3)) { sum += i }
    println("int-sum:$sum")
}

private fun caseErasedGenericDiscardedStatementResult() {
    val m = java.util.concurrent.ConcurrentHashMap<String, Int>()
    m.putIfAbsent("a", 1)
    m.putIfAbsent("a", 2)
    m.replace("a", 9)
    m.putIfAbsent("b", 3)
    println(m["a"])
    println(m["b"])
    val kept = m.putIfAbsent("a", 7)
    println(kept)
    for (i in 1..2) {
        m.putIfAbsent("c", i)
    }
    println(m["c"])
}

private fun <C : R, R> C.nonInlineDependentReturn(keep: Boolean, fallback: () -> R): R =
    if (keep) this else fallback()

private inline fun <C : R, R> C.inlineDependentReturn(keep: Boolean, fallback: () -> R): R =
    if (keep) this else fallback()

private fun <T> unknownDependentReturn(value: T): Any? =
    value.inlineDependentReturn(false) { null }

private class DependentReturnProducer<out T>(val value: T)

private fun caseInlineDependentReturnCarrier() {
    val text = "kept"
    val sequence: CharSequence = "sequence"
    val regular: Any = text.nonInlineDependentReturn(true) { 41 }
    val spliced: Any = text.inlineDependentReturn(true) { 42 }
    val splicedSequence: Any = sequence.inlineDependentReturn(true) { 43 }
    val fallback: Any = text.inlineDependentReturn(false) { 44 }
    val nullable: Any? = text.inlineDependentReturn(true) { null }
    val missing: Any? = text.inlineDependentReturn(false) { null }
    val control: Any = "control"
    val covariant: DependentReturnProducer<Any> =
        DependentReturnProducer(text.inlineDependentReturn(true) { 45 })
    println(regular is String)
    println(spliced is String)
    println(splicedSequence is String)
    println(fallback)
    println(nullable is String)
    println(missing == null)
    println(control is String)
    println(covariant.value is String)
    println(unknownDependentReturn("unknown") == null)
    val primitive: Any = 7.inlineDependentReturn<Int, Any>(true) { "fallback" }
    println(primitive)
}

private fun caseDirectImportsCallSingletonExtensionGetters() {
    println(MAX_VALUE)
    println(longMin)
    println(INFINITE)
    println(zeroDuration)
    println(MAX_VALUE == Int.MAX_VALUE)
    println(INFINITE == Duration.INFINITE)
    println(zeroDuration == Duration.ZERO)
}

private fun String.maximum(): Int = MAX_VALUE
private class CompanionImportReceiverReader {
    fun minimum(): Long = longMin
    fun printZero() { with("receiver") { println(zeroDuration) } }
}
private fun caseDirectImportsKeepSingletonReceiverInOtherReceiverScopes() {
    println("receiver".maximum())
    println(CompanionImportReceiverReader().minimum())
    CompanionImportReceiverReader().printZero()
    val MAX_VALUE = 7
    println(MAX_VALUE)
}

// KUU-2148: ordinary recursive callbacks need emitted native bodies.
fun process(value: Int, handler: (Int) -> Int): Int {
    return if (value == 0) handler(value) else process(value - 1, handler)
}

fun Int.processExtension(handler: (Int) -> Int): Int {
    return if (this == 0) handler(this) else (this - 1).processExtension(handler)
}

fun even(value: Int, handler: (Int) -> Int): Int {
    return if (value == 0) handler(value) else odd(value - 1, handler)
}

fun odd(value: Int, handler: (Int) -> Int): Int {
    return if (value == 0) handler(value + 1) else even(value - 1, handler)
}

fun defaultProcess(value: Int, handler: (Int) -> Int = { it + 3 }): Int {
    return if (value == 0) handler(value) else defaultProcess(value - 1, handler)
}

fun wrappedProcess(value: Int, handler: (Int) -> Int): Int {
    return if (value == 0) handler(value) else inlineStep(value - 1, handler)
}
inline fun inlineStep(value: Int, noinline handler: (Int) -> Int): Int = wrappedProcess(value, handler)

fun plain(value: Int, handler: (Int) -> Int): Int = handler(value)
inline fun explicitInline(value: Int, handler: (Int) -> Int): Int = handler(value)

private fun caseMigratedNoninlineRecursiveCallback() {
    println(process(5) { it + 7 })
    val offset = 11
    val captured: (Int) -> Int = { it + offset }
    println(process(value = 4, handler = captured))
    println(3.processExtension(captured))
    println(even(4, captured))
    println(even(3, captured))
    println(defaultProcess(4))
    println(wrappedProcess(4, captured))
    val reference = ::process
    println(reference(3, captured))
    println(plain(2, captured))
    println(explicitInline(3, captured))
    try {
        process(3) { throw IllegalArgumentException("callback") }
    } catch (e: IllegalArgumentException) {
        println("caught")
    }
}

// KUU-3786: an unchecked cast into a generic superclass erases the type
// argument, so a `T`-bounded member used inside the callee can receive an
// object that violates the bound. Kotlin/JVM inserts `checkcast` on the
// member's declaring type for the erased receiver, producing a catchable
// ClassCastException — without it the native vtable/itable lookup indexed
// a foreign layout and trapped (`Virtual dispatch failed`).
// Mirrors kotlin/testData/codegen/box/casts/uncheckedCast8.kt.
interface I1
interface I2 { val z: Int }
interface I3 { var w: Int }
open class Bound { open fun member(): Int = 7 }
open class MigratedCheckcastBase<T : I1> { open fun call(x: T): I1 = x }
open class Contra<in T : I1> { open fun call(x: T): I1 = x }
open class NullableBase<T : I1> { open fun call(x: T?): I1? = x }

class IfaceGet<T> : MigratedCheckcastBase<T>() where T : I1, T : I2 {
    override fun call(x: T): I1 { println(x.z); return x }
}
class IfaceSet<T> : MigratedCheckcastBase<T>() where T : I1, T : I3 {
    override fun call(x: T): I1 { x.w = 9; println(x.w); return x }
}
class ClassBound<T> : MigratedCheckcastBase<T>() where T : I1, T : Bound {
    override fun call(x: T): I1 { println(x.member()); return x }
}
class ContraBound<in T> : Contra<T>() where T : I1, T : I2 {
    override fun call(x: T): I1 { println(x.z); return x }
}
class SafeBound<T> : NullableBase<T>() where T : I1, T : I2 {
    override fun call(x: T?): I1? { println(x?.z); return x }
}

class Wrong : I1
class GetD : I1, I2 { override val z = 42 }
class SetD : I1, I3 { override var w = 5 }
class ClassD : I1, Bound()

private fun caseMigratedGenericBoundCheckcast() {
    println(try { (IfaceGet<GetD>() as MigratedCheckcastBase<Wrong>).call(Wrong()); "FAIL" }
        catch (e: ClassCastException) { "iface-get OK" })
    println(try { (IfaceSet<SetD>() as MigratedCheckcastBase<Wrong>).call(Wrong()); "FAIL" }
        catch (e: ClassCastException) { "iface-set OK" })
    println(try { (ClassBound<ClassD>() as MigratedCheckcastBase<Wrong>).call(Wrong()); "FAIL" }
        catch (e: ClassCastException) { "class-bound OK" })
    println(try { (ContraBound<GetD>() as Contra<Wrong>).call(Wrong()); "FAIL" }
        catch (e: ClassCastException) { "contra-bound OK" })
    println(try { (SafeBound<GetD>() as NullableBase<Wrong>).call(Wrong()); "FAIL" }
        catch (e: ClassCastException) { "safe-bound OK" })
    // Valid receivers still dispatch through the same erased boundary.
    (IfaceGet<GetD>() as MigratedCheckcastBase<GetD>).call(GetD())
    (ClassBound<ClassD>() as MigratedCheckcastBase<ClassD>).call(ClassD())
    (IfaceSet<SetD>() as MigratedCheckcastBase<SetD>).call(SetD())
}

fun <T : List<String>> dynamicIndexOf(list: T, target: String): Int = list.indexOf(target)
fun <T : List<String>> dynamicLastIndexOf(list: T, target: String): Int = list.lastIndexOf(target)

private fun caseMigratedPrelinkedDefaults() {
    val items = listOf("a", "b", "a")
    println(dynamicIndexOf(items, "a"))
    println(dynamicLastIndexOf(items, "a"))
    val ctx = EmptyCoroutineContext
    println(ctx[ContinuationInterceptor] == null)
    println(ctx.minusKey(ContinuationInterceptor) === EmptyCoroutineContext)
}

private fun readonlyVarargArrayTransforms(vararg values: String) {
    println(values.mapIndexed { index, text -> "$index:$text" })
    println(values.filterIndexed { index, text -> index != 0 && text.startsWith("pre") })
    println(values.filterNot { it == "present" })
}

private fun caseMigratedBoundMapSizePropertyReference() {
    val map = mapOf(1 to "a")
    println(map.size)
    val reference = map::size
    println(reference.get())
}

private class extraRefA {
    fun text(): String = "member"
    fun number(): Int = 42
}
private fun extraRefTopLevel(): String = "top"
private val extraRefGlobalMember: (extraRefA) -> String = extraRefA::text
private val extraRefGlobalTop: () -> String = ::extraRefTopLevel
private val extraRefGlobalBound: () -> String = extraRefA()::text
private val extraRefGlobalNumber: (extraRefA) -> Int = extraRefA::number
private fun caseMigratedTopLevelStringReferences() {
    print(extraRefGlobalMember(extraRefA())); print("|")
    print(extraRefGlobalTop()); print("|")
    print(extraRefGlobalBound()); print("|")
    print(extraRefGlobalNumber(extraRefA())); print("|\n")
    val localMember: (extraRefA) -> String = extraRefA::text
    val localTop: () -> String = ::extraRefTopLevel
    val localBound: () -> String = extraRefA()::text
    val localNumber: (extraRefA) -> Int = extraRefA::number
    print(localMember(extraRefA())); print("|")
    print(localTop()); print("|")
    print(localBound()); print("|")
    print(localNumber(extraRefA())); print("|\n")
}

private fun extraRefFoo(): String = "foo1"
private fun extraRefFoo(i: Int): String = "foo2"
private val extraRefF1: () -> String = ::extraRefFoo
private val extraRefF2: (Int) -> String = ::extraRefFoo
private fun extraRefFoo1() {}
private fun extraRefFoo2(i: Int) {}
private fun extraRefBar(f: () -> Unit): String = "bar1"
private fun extraRefBar(f: (Int) -> Unit): String = "bar2"
private fun extraRefBox(): String {
    val x1 = extraRefF1()
    if (x1 != "foo1") return "Fail 1: $x1"
    val x2 = extraRefF2(0)
    if (x2 != "foo2") return "Fail 2: $x2"
    val y1 = extraRefBar(::extraRefFoo1)
    if (y1 != "bar1") return "Fail 3: $y1"
    val y2 = extraRefBar(::extraRefFoo2)
    if (y2 != "bar2") return "Fail 4: $y2"
    return "OK"
}
private fun caseMigratedTopLevelOverloadedReferences() { print(extraRefBox()) }

interface ReifiedNullableMarker
open class ReifiedNullableA : ReifiedNullableMarker
class ReifiedNullableChild : ReifiedNullableA()
class ReifiedNullableOther

inline fun <reified T> Any?.isNullableT(): Boolean = this is T?
inline fun <reified T> Any?.isNotNullableT(): Boolean = this !is T?
inline fun <reified T> Any?.castNullableT(): T? = this as T?
inline fun <reified T> Any?.safeCastNullableT(): T? = this as? T?
inline fun <reified T> Any?.isT(): Boolean = this is T
inline fun <reified T> Any?.forwardNullableT(): Boolean = this.isT<T?>()
inline fun <reified T> nullablePredicate(): (Any?) -> Boolean = { it is T? }

private fun caseReifiedNullableTypeChecks() {
    println("checks")
    println(null.isNullableT<ReifiedNullableA>())
    println(ReifiedNullableA().isNullableT<ReifiedNullableA>())
    println(ReifiedNullableChild().isNullableT<ReifiedNullableA>())
    println(ReifiedNullableA().isNullableT<ReifiedNullableMarker>())
    println(ReifiedNullableOther().isNullableT<ReifiedNullableA>())
    println(ReifiedNullableA().isNotNullableT<ReifiedNullableA>())
    println(ReifiedNullableOther().isNotNullableT<ReifiedNullableA>())
    println(null.isNullableT<ReifiedNullableA?>())
    println(ReifiedNullableA().isNullableT<ReifiedNullableA?>())
    println(42.isNullableT<Int>())
    println(42.isNullableT<String>())
    println(null.isT<ReifiedNullableA>())
    println(null.isT<ReifiedNullableA?>())

    println("forwarded")
    println(null.forwardNullableT<ReifiedNullableA>())
    println(ReifiedNullableA().forwardNullableT<ReifiedNullableA>())
    println(ReifiedNullableOther().forwardNullableT<ReifiedNullableA>())
    println(ReifiedNullableA().forwardNullableT<ReifiedNullableA?>())

    println("captured")
    val predicate = nullablePredicate<ReifiedNullableA>()
    println(predicate(null))
    println(predicate(ReifiedNullableA()))
    println(predicate(ReifiedNullableOther()))

    println("casts")
    println(null.castNullableT<ReifiedNullableA>() == null)
    println(ReifiedNullableA().castNullableT<ReifiedNullableA>() != null)
    println(ReifiedNullableA().safeCastNullableT<ReifiedNullableA>() != null)
    println(ReifiedNullableOther().safeCastNullableT<ReifiedNullableA>() == null)
    try {
        ReifiedNullableOther().castNullableT<ReifiedNullableA>()
        println("unexpected")
    } catch (error: ClassCastException) {
        println("caught")
    }
}

// KUU-2387: erased casts retain the non-null upper-bound contract.
fun <T : Any> strict(value: Any?): T = value as T
fun <T : Any> explicitNullable(value: Any?): T? = value as T?
fun <T> unconstrained(value: Any?): T = value as T
fun <T : Any?> nullableBound(value: Any?): T = value as T
fun <T : Any> safeStrict(value: Any?): T? = value as? T
fun <T : Any?> safeNullable(value: Any?): T? = value as? T
fun <U : Any, T : U> dependent(value: Any?): T = value as T
fun <U, T : U> nullableDependent(value: Any?): T = value as T
inline fun <reified T : Any> reifiedStrict(value: Any?): T = value as T
inline fun <reified T : Any> reifiedExplicitNullable(value: Any?): T? = value as T?
inline fun <reified T : Any?> reifiedNullable(value: Any?): T = value as T
inline fun <reified T : Any> reifiedSafe(value: Any?): T? = value as? T
inline fun <reified T : Any?> reifiedSafeNullable(value: Any?): T? = value as? T

fun <T : Any> valueControl(value: T): T = value as T
inline fun <T : Any> inlineValueControl(value: T): T = value as T
fun <T> definitelyNotNull(value: T) = value as (T & Any)

private fun caseGenericNonNullCast() {
    println(try { definitelyNotNull<Any?>(null); "FAIL" } catch (e: NullPointerException) { definitelyNotNull("OK") })
    println(definitelyNotNull("OK"))
    println(try { strict<String>(null); "NO_THROW" } catch (e: NullPointerException) { "NPE" })
    println(explicitNullable<String>(null) == null)
    println(unconstrained<String?>(null) == null)
    println(nullableBound<String?>(null) == null)
    println(safeStrict<String>(null) == null)
    println(safeNullable<String?>(null) == null)
    println(try { dependent<Any, String>(null); "NO_THROW" } catch (e: NullPointerException) { "NPE" })
    println(nullableDependent<Any?, String?>(null) == null)
    println(try { reifiedStrict<String>(null); "NO_THROW" } catch (e: NullPointerException) { "NPE" })
    println(reifiedExplicitNullable<String>(null) == null)
    println(reifiedNullable<String?>(null) == null)
    println(reifiedSafe<String>(null) == null)
    println(reifiedSafeNullable<String?>(null) == null)
    println(try { reifiedNullable<String>(null); "NO_THROW" } catch (e: NullPointerException) { "NPE" })
    println(strict<String>("OK"))
    println(explicitNullable<String>("OK"))
    println(unconstrained<String>("OK"))
    println(nullableBound<String>("OK"))
    println(safeStrict<String>("OK"))
    println(safeNullable<String>("OK"))
    println(dependent<Any, String>("OK"))
    println(nullableDependent<Any?, String>("OK"))
    println(reifiedStrict<String>("OK"))
    println(reifiedExplicitNullable<String>("OK"))
    println(reifiedNullable<String>("OK"))
    println(reifiedSafe<String>("OK"))
    println(reifiedSafeNullable<String>("OK"))
    println(valueControl("OK"))
    println(inlineValueControl("OK"))
    println(valueControl(Long.MIN_VALUE))
    println(inlineValueControl(Long.MIN_VALUE))
    println(valueControl(false))
    println(inlineValueControl(false))
    println(valueControl(0))
    println(inlineValueControl(0))
    println(valueControl(-0.0).toRawBits() == Long.MIN_VALUE)
    println(inlineValueControl(-0.0).toRawBits() == Long.MIN_VALUE)
    println(valueControl(9223372036854775808uL) == 9223372036854775808uL)
    println(inlineValueControl(9223372036854775808uL) == 9223372036854775808uL)
    println(strict<Long>(Long.MIN_VALUE) == Long.MIN_VALUE)
}

// Adapted from JetBrains Kotlin v2.3.10 compiler/testData/codegen/box/casts/asWithGeneric.kt.
// The main wrapper prints the upstream box result for native execution tests.
fun <T> test1() = null as T

fun <T> test2(): T {
    val a: Any? = null
    return a as T
}

fun <T: Any> test3() = null as T

fun box(): String {
    if (test1<Int?>() != null) return "fail: test1"
    if (test2<Int?>() != null) return "fail: test2"

    var result3 = "fail"
    try {
        test3<Int>()
    } catch (e: NullPointerException) {
        result3 = "OK"
    }
    if (result3 != "OK") return "fail: test3"

    return "OK"
}

private fun caseAsWithGenericBox() {
    println(box())
}

fun main() {
    println("[migrated_bound_map_size_property_reference]")
    caseMigratedBoundMapSizePropertyReference()
    println("[lazy_delegate_extension_scope_controls]")
    caseKuu2008LazyDelegateScopeControls()
    println("[erased_generic_value_boundaries]")
    caseCachedErasedGenericValueDestinations()
    println("[migrated_generic_bound_checkcast]")
    caseMigratedGenericBoundCheckcast()
    println("[migrated_prelinked_defaults]")
    caseMigratedPrelinkedDefaults()

    println("[migrated_noninline_recursive_callback]")
    caseMigratedNoninlineRecursiveCallback()

    println("[inline_dependent_return_carrier]")
    caseInlineDependentReturnCarrier()
    println("[collection_count_predicate_variants]")
    caseKuu1926CollectionCountVariants()
    println("[erased_generic_claim_consumers]")
    caseErasedGenericClaimConsumers()
    println("[erased_generic_member_result_claim]")
    caseErasedGenericMemberResultClaim()
    println("[erased_generic_discarded_statement_result]")
    caseErasedGenericDiscardedStatementResult()
    println("[bundled_nullable_unit]")
    caseBundledNullableUnitValues()
    println("[DirectImportsCallSingletonExtensionGetters]")
    caseDirectImportsCallSingletonExtensionGetters()
    println("[DirectImportsKeepSingletonReceiverInOtherReceiverScopes]")
    caseDirectImportsKeepSingletonReceiverInOtherReceiverScopes()
    println("[readonly_vararg_array_transforms]")
    readonlyVarargArrayTransforms("present", "other", "present", "prefix")
    println("[function_typed_property_invocation]")
    caseFunctionTypedPropertyInvocation()
    println("[function_typed_property_unit_return]")
    caseFunctionTypedPropertyUnitReturn()
    println("[function_typed_property_two_params]")
    caseFunctionTypedPropertyTwoParams()
    println("[function_typed_property_read_then_invoke]")
    caseFunctionTypedPropertyReadThenInvoke()
    println("[function_typed_property_getter]")
    caseFunctionTypedPropertyGetter()
    println("[function_typed_interface_property]")
    caseFunctionTypedInterfaceProperty()
    println("[function_typed_property_safe_call]")
    caseFunctionTypedPropertySafeCall()
    println("[function_typed_object_member]")
    caseFunctionTypedObjectMember()
    println("[function_typed_object_literal_property]")
    caseFunctionTypedObjectLiteralProperty()
    println("[function_typed_property_zero_params]")
    caseFunctionTypedPropertyZeroParams()
    println("[function_typed_property_explicit_invoke]")
    caseFunctionTypedPropertyExplicitInvoke()
    println("[nullable_function_typed_property_invoke]")
    caseNullableFunctionTypedPropertyInvoke()
    println("[nullable_function_typed_local_invoke]")
    caseNullableFunctionTypedLocalInvoke()
    println("[numeric_named_callable_value]")
    caseNumericNamedCallableValue()
    println("[numeric_named_ordinary_defaulted_calls]")
    caseNumericNamedOrdinaryDefaultedCalls()
    println("[value_class_double_survives_erased_map_and_any_to_string]")
    caseValueClassDoubleSurvivesErasedMapAndAnyToString()
    println("[user_callable_implementations_keep_source_dispatch]")
    caseUserCallableImplementationsKeepSourceDispatch()
    println("[function_nominal_type_dispatch]")
    caseFunctionNominalTypeDispatch()
    println("[kuu2023_local_operator_captures]")
    case_kuu2023_local_operator_captures()
    println("[kuu2023_local_operator_controls]")
    case_kuu2023_local_operator_controls()
    println("[reference_vararg_array_higher_order_functions]")
    caseReferenceVarargArrayHigherOrderFunctions()
    println("[boolean_to_string_sam_reference_uses_boolean_receiver]")
    caseBooleanToStringSamReferenceUsesBooleanReceiver()
    println("[bound_member_function_reference_with_temporary_receiver_links]")
    caseBoundMemberFunctionReferenceWithTemporaryReceiverLinks()
    println("[captured_extension_function_reference_materializes_with_its_target_name]")
    caseCapturedExtensionFunctionReferenceMaterializesWithItsTargetName()
    println("[constructor_parameters_and_call_by_defaults]")
    caseConstructorParametersAndCallByDefaults()
    println("[value_class_interface_defaults_across_marker_bit]")
    caseValueClassInterfaceDefaultsAcrossMarkerBit()
    println("[class_interface_defaults_across_marker_bit]")
    caseClassInterfaceDefaultsAcrossMarkerBit()
    println("[default_arguments_across_mask_words]")
    caseDefaultArgumentsAcrossMaskWords()
    println("[data_class_copy_appears_in_class_members]")
    caseDataClassCopyAppearsInClassMembers()
    println("[function_reference_callable_members]")
    caseFunctionReferenceCallableMembers()
    println("[generic_callable_reference_conformed_to_k_function_n_exposes_k_callable_members]")
    caseGenericCallableReferenceConformedToKFunctionNExposesKCallableMembers()
    println("[identical_fun_interface_constructor_references_compare_equal]")
    caseIdenticalFunInterfaceConstructorReferencesCompareEqual()
    println("[inherited_generic_property_reference_reads_stored_value]")
    caseInheritedGenericPropertyReferenceReadsStoredValue()
    println("[expected_type_same_named_property_and_function]")
    caseExpectedTypeSameNamedPropertyAndFunction()
    println("[primitive_to_string_references_in_sequences]")
    casePrimitiveToStringReferencesInSequences()
    println("[vararg_k_parameter_types_use_corresponding_array_types]")
    caseVarargKParameterTypesUseCorrespondingArrayTypes()
    println("[local_function_vararg_arrays]")
    caseLocalFunctionVarargArrays()
    println("[primitive_vararg_contains_and_lists]")
    casePrimitiveVarargContainsAndLists()
    println("[tailrec_vararg_spread_lambda]")
    caseTailrecVarargSpreadLambda()
    println("[generic_null_comparisons_respect_nullable_type_arguments]")
    caseGenericNullComparisonsRespectNullableTypeArguments()
    caseGenericLambdaBridgeCast()
    println("[generic_unchecked_cast_null_assertion]")
    caseGenericUncheckedCastNullAssertion()
    println("[generic_fold_lambda_checkcast_unbox]")
    caseGenericFoldLambdaCheckcastUnbox()
    println("[list_reduce_accumulator_independent_type]")
    caseListReduceAccumulatorIndependentType()
    caseGenericExtensionLambdaBridgeCast()
    println("[definitely_nonnull_type_parameter_cast]")
    case_codegen_definitely_nonnull_type_parameter_cast()
    println("[kuu_3171_nullable_generic_as_cast]")
    case_codegen_kuu_3171_nullable_generic_as_cast()
    println("[null_as_generic_type_parameter]")
    case_codegen_null_as_generic_type_parameter()
    println("[generic_overload] ${caseGenericOverload()}")
    println("[migrated_nullable_any_value_class_generic_lambda]")
    case_migrated_nullable_any_value_class_generic_lambda()
    println("[migrated_finally_nested_try_generic_lambda]")
    case_migrated_finally_nested_try_generic_lambda()
    println("[migrated_generic_identity_lambda_arguments]")
    case_migrated_generic_identity_lambda_arguments()
    println("[migrated_generic_higher_order_function_values]")
    case_migrated_generic_higher_order_function_values()
    println("[migrated_generic_companion_extension_lambda]")
    case_migrated_generic_companion_extension_lambda()
    println("[pair_string_first_property]")
    casePairStringFirstProperty()
    println("[generic_function_value_pair_field_string]")
    caseGenericFunctionValuePairFieldString()
    println("[generic_function_value_pair_field_int]")
    caseGenericFunctionValuePairFieldInt()
    println("[generic_function_value_triple_field]")
    caseGenericFunctionValueTripleField()
    println("[generic_function_value_user_defined_class_field]")
    caseGenericFunctionValueUserDefinedClassField()
    println("[nested_generic_function_type_constraint]")
    caseNestedGenericFunctionTypeConstraint()
    println("[generic_function_value_list_of]")
    caseGenericFunctionValueListOf()
    println("[generic_function_value_set_of]")
    caseGenericFunctionValueSetOf()
    println("[generic_function_value_list_of_multiple_elements]")
    caseGenericFunctionValueListOfMultipleElements()
    println("[generic_function_value_array_of]")
    caseGenericFunctionValueArrayOf()
    println("[array_of_ordinary_elements]")
    caseArrayOfOrdinaryElements()
    println("[generic_function_value_mutable_list_add]")
    caseGenericFunctionValueMutableListAdd()
    println("[vararg_upcast] ${caseVarargUpcast()}")
    println("[contextual_member_extension_default]")
    caseContextualMemberExtensionDefault()
    println("[named_context_function_parameter]")
    caseNamedContextFunctionParameter()
    println("[context_parameter_sam_lambda]")
    caseContextParameterSamLambda()
    println("[contextual_postfix_increment]")
    caseContextualPostfixIncrement()
    println("[second_context_suspend_extension]")
    caseSecondContextSuspendExtension()
    println("[elvis_generic_inference] ${caseElvisGenericInference()}")
    println("[migrated_nullable_generic_default_elvis]")
    caseMigratedNullableGenericDefaultElvis()
    println("[callable_reference_equality_coercion_to_unit]")
    caseCallableReferenceUnitCoercionEquality()
    println("[function_reference_name_call]")
    caseFunctionReferenceNameAndCall()
    println("[kclass_builtin_direct_supertypes]")
    caseBuiltinKClassDirectSupertypes()
    println("[bound_class_literal_metadata]")
    caseBoundClassLiteralMetadata()
    println("[array_class_literal_component_identity]")
    caseArrayClassLiteralComponentIdentity()
    println("[definitely_non_null_typeof_metadata]")
    caseDefinitelyNonNullTypeOfMetadata()
    println("[ktype_classifier_kclass_cast]")
    caseKTypeClassifierKClassCast()
    println("[copyable_throwable_recursive_bound]")
    caseCopyableThrowableRecursiveBound()
    println("[reflection_constructor_vararg_arrays]")
    caseReflectionConstructorVarargArrays()
    println("[list_unbound_property_reference]")
    caseListUnboundPropertyReference()
    caseReifiedComponentForwarding()
    println("[reified_extension_property_getter]")
    caseReifiedExtensionPropertyGetter()
    caseAdaptedDefaultArgumentReferenceEquality()
    caseGenericCallableReferenceMetadata()
    println("[vtable_bridge_unbox_params]")
    caseVtableBridgeUnboxParams()
    println("[itable_bridge_unbox_params]")
    caseItableBridgeUnboxParams()
    println("[lambda_returned_from_if_expr_body]")
    caseLambdaReturnedFromIfExprBody()
    println("[brace_lambda_branch_literal]")
    caseBraceLambdaBranchLiteral()
    println("[default_value_constructor_call] ${caseDefaultValueConstructorCall()}")
    println("[default_value_companion_property_read] ${caseDefaultValueCompanionPropertyRead()}")
    println("[member_default_value_constructor_call] ${caseMemberDefaultValueConstructorCall()}")
    println("[primary_ctor_default_value_constructor_call] ${casePrimaryCtorDefaultValueConstructorCall()}")
    println("[secondary_ctor_default_value_constructor_call] ${caseSecondaryCtorDefaultValueConstructorCall()}")
    println("[default_value_references_earlier_parameter] ${caseDefaultValueReferencesEarlierParameter()}")
    println("[llvm_string_vararg_three_args]")
    caseLLVMStringVarargThreeArgs()
    println("[llvm_string_varargs_reflection]")
    caseLLVMStringVarargsReflection()
    println("[llvm_jvm_overloads_default_stub]")
    caseLLVMJvmOverloadsDefaultStub()
    println("[top_level_reduced]")
    caseMigratedTopLevelStringReferences()
    println("[top_level_overloaded]")
    caseMigratedTopLevelOverloadedReferences()
    println("[fixture_inference_pcla_builder_callable_reference_safe_call]")
    caseFixturePclaBuilderCallableReferenceSafeCall()
    println("[fixture_inference_pcla_builder_nested_generic_call]")
    caseFixturePclaBuilderNestedGenericCall()
    println("[fixture_inference_pcla_source_sink_generic_function_call]")
    caseFixturePclaSourceSinkGenericFunctionCall()
    println("[fixture_inference_pcla_type_info_source_builder_parameters]")
    caseFixturePclaTypeInfoSourceBuilderParameters()
    println("[fixture_inference_pcla_type_info_source_builder_receivers]")
    caseFixturePclaTypeInfoSourceBuilderReceivers()
    println("[kuu2045_array_max_by]")
    case_kuu2045_array_max_by()
}


private fun caseLLVMStringVarargThreeArgs() {
    println(TextBundle("a", "b", "c").count)
}


annotation class LLVMVarargNames(val label: String, vararg val values: String)
fun llvmVarargCollect(vararg values: String): Int = values.size
fun llvmVarargSum(vararg values: Int): Int = values.sum()

private fun caseLLVMStringVarargsReflection() {
    val constructor = LLVMVarargNames::class.constructors.single()
    val names = constructor.call("label", arrayOf("a", "b"))
    println(names.label)
    println(names.values.size)
    println(names.values[1])
    println(::llvmVarargCollect.call(arrayOf("x", "y", "z")))
    println(::llvmVarargSum.call(intArrayOf(2, 3)))
}

class LLVMOverloadsGreeter {
    @JvmName("helloForJava")
    @JvmOverloads
    fun greet(prefix: String = "Hello", suffix: String = "!"): String {
        return prefix + suffix
    }
}

private fun caseLLVMJvmOverloadsDefaultStub() {
    val greeter = LLVMOverloadsGreeter()
    println(greeter.greet())
    println(greeter.greet("Hi"))
}


@OptIn(ExperimentalStdlibApi::class)
fun fixturePclaBuilderCallableReferenceSafeCallTest(s: String?): Int {
    val list = buildList {
        s?.let(::add)
    }
    return list.size
}

fun fixturePclaBuilderCallableReferenceSafeCallBox(): String {
    return when (fixturePclaBuilderCallableReferenceSafeCallTest("hello")) {
        1 -> "OK"
        else -> "Error"
    }
}

private fun caseFixturePclaBuilderCallableReferenceSafeCall() {
    println(fixturePclaBuilderCallableReferenceSafeCallBox())
}

// KUU-2925: A generic call using the builder receiver in the alternate branch
// must not corrupt the PCLA receiver used by the successful yield branch.
class FixturePclaBuilderNestedGenericCallBuildee<CT> {
    var r: CT? = null
    fun yield(arg: CT) {
        r = arg
    }
}

fun <FT> fixturePclaBuilderNestedGenericCallBuild(instructions: FixturePclaBuilderNestedGenericCallBuildee<FT>.() -> Unit): FixturePclaBuilderNestedGenericCallBuildee<FT> {
    return FixturePclaBuilderNestedGenericCallBuildee<FT>().apply(instructions)
}

class FixturePclaBuilderNestedGenericCallLogger {
    fun error() {
        throw RuntimeException("")
    }
}

fun <T> fixturePclaBuilderNestedGenericCallLogger(arg: T): FixturePclaBuilderNestedGenericCallLogger = FixturePclaBuilderNestedGenericCallLogger()

private fun caseFixturePclaBuilderNestedGenericCall() {
    val b = fixturePclaBuilderNestedGenericCallBuild {
        if ("".hashCode() == 0) {
            yield("OK")
        } else {
            fixturePclaBuilderNestedGenericCallLogger(this).error()
        }
    }
    println(b.r ?: "fail")
}

fun fixturePclaSourceSinkGenericFunctionCallBox(): String {
    fixturePclaSourceSinkGenericFunctionCallTestYield()
    fixturePclaSourceSinkGenericFunctionCallTestMaterialize()
    return "OK"
}

fun fixturePclaSourceSinkGenericFunctionCallTestYield() {
    val arg: FixturePclaSourceSinkGenericFunctionCallUserKlass = FixturePclaSourceSinkGenericFunctionCallUserKlass()
    fixturePclaSourceSinkGenericFunctionCallBuild {
        yield(fixturePclaSourceSinkGenericFunctionCallId(arg))
    }
}

fun fixturePclaSourceSinkGenericFunctionCallTestMaterialize() {
    fun consume(arg: FixturePclaSourceSinkGenericFunctionCallUserKlass) {}
    fixturePclaSourceSinkGenericFunctionCallBuild {
        consume(fixturePclaSourceSinkGenericFunctionCallId(materialize()))
    }
}

class FixturePclaSourceSinkGenericFunctionCallBuildee<CT> {
    fun yield(arg: CT) {}
    fun materialize(): CT = FixturePclaSourceSinkGenericFunctionCallUserKlass() as CT
}

fun <FT> fixturePclaSourceSinkGenericFunctionCallBuild(instructions: FixturePclaSourceSinkGenericFunctionCallBuildee<FT>.() -> Unit): FixturePclaSourceSinkGenericFunctionCallBuildee<FT> =
    FixturePclaSourceSinkGenericFunctionCallBuildee<FT>().apply(instructions)

class FixturePclaSourceSinkGenericFunctionCallUserKlass

fun <T> fixturePclaSourceSinkGenericFunctionCallId(arg: T): T = arg

private fun caseFixturePclaSourceSinkGenericFunctionCall() {
    println(fixturePclaSourceSinkGenericFunctionCallBox())
}

fun fixturePclaTypeInfoSourceBuilderParametersBox(): String {
    fixturePclaTypeInfoSourceBuilderParametersTestYield()
    return "OK"
}

fun fixturePclaTypeInfoSourceBuilderParametersTestYield() {
    fixturePclaTypeInfoSourceBuilderParametersBuild {
        yield(it)
    }
}

class FixturePclaTypeInfoSourceBuilderParametersBuildee<CT> {
    fun yield(arg: CT) {}
}

fun <FT> fixturePclaTypeInfoSourceBuilderParametersBuild(instructions: FixturePclaTypeInfoSourceBuilderParametersBuildee<FT>.(FixturePclaTypeInfoSourceBuilderParametersUserKlass) -> Unit): FixturePclaTypeInfoSourceBuilderParametersBuildee<FT> =
    FixturePclaTypeInfoSourceBuilderParametersBuildee<FT>().apply { this.instructions(FixturePclaTypeInfoSourceBuilderParametersUserKlass()) }

class FixturePclaTypeInfoSourceBuilderParametersUserKlass

private fun caseFixturePclaTypeInfoSourceBuilderParameters() {
    println(fixturePclaTypeInfoSourceBuilderParametersBox())
}

fun fixturePclaTypeInfoSourceBuilderReceiversBox(): String {
    fixturePclaTypeInfoSourceBuilderReceiversTestYield()
    return "OK"
}

fun fixturePclaTypeInfoSourceBuilderReceiversTestYield() {
    fixturePclaTypeInfoSourceBuilderReceiversBuild {
        it.yield(this)
    }
}

class FixturePclaTypeInfoSourceBuilderReceiversBuildee<CT> {
    fun yield(arg: CT) {}
}

fun <FT> fixturePclaTypeInfoSourceBuilderReceiversBuild(instructions: FixturePclaTypeInfoSourceBuilderReceiversUserKlass.(FixturePclaTypeInfoSourceBuilderReceiversBuildee<FT>) -> Unit): FixturePclaTypeInfoSourceBuilderReceiversBuildee<FT> =
    FixturePclaTypeInfoSourceBuilderReceiversBuildee<FT>().apply { FixturePclaTypeInfoSourceBuilderReceiversUserKlass().instructions(this) }

class FixturePclaTypeInfoSourceBuilderReceiversUserKlass

private fun caseFixturePclaTypeInfoSourceBuilderReceivers() {
    println(fixturePclaTypeInfoSourceBuilderReceiversBox())
    println("[reified_nullable_type_checks]")
    caseReifiedNullableTypeChecks()
    println("[generic_nonnull_cast]")
    caseGenericNonNullCast()
    println("[as_with_generic]")
    caseAsWithGenericBox()
}

// KUU-2045: Array<out T>.maxBy selector, empty/singleton, and first-tie contracts.
// Consumer call: https://github.com/xenomachina/xenocom/blob/745f41619f2e230b2705fa50835bb85ea6532963/src/main/kotlin/TextTerm.kt
fun largest(xs: Array<MutableList<String>>): MutableList<String> = xs.maxBy { it.size }

fun largest(xs: List<MutableList<String>>): MutableList<String> = xs.maxBy { it.size }

fun clear(xs: Array<Any?>) { for (i in 1 until 2) xs[i] = null }

fun columnHeight(columns: Array<MutableList<String>>): Int {
    val height = columns.maxBy { it.size }?.size ?: 0
    return height
}

fun projectedLongest(xs: Array<out CharSequence>): CharSequence = xs.maxBy { it.length }

fun earlyReturn(xs: Array<String>): String {
    xs.maxBy { if (it == "stop") return "returned" else it.length }
    return "finished"
}

class Rank(val value: Int) : Comparable<Rank> {
    override fun compareTo(other: Rank): Int = value.compareTo(other.value)
}

private fun case_kuu2045_array_max_by() {
    val first = mutableListOf("a", "b")
    val tied = mutableListOf("c", "d")
    val columns = arrayOf(mutableListOf("x"), first, tied)
    println(largest(columns) === first)
    println(columnHeight(columns))
    val listColumns: List<MutableList<String>> = listOf(mutableListOf("x"), first, tied)
    println(largest(listColumns) === first)
    val slots = arrayOf<Any?>("kept", "cleared")
    clear(slots)
    println(slots[0])
    println(slots[1] == null)

    var calls = 0
    try {
        emptyArray<String>().maxBy { calls++; it.length }
        println("missing exception")
    } catch (e: NoSuchElementException) {
        println("empty")
        println(e.message == null)
    }
    println(calls)
    println(arrayOf("only").maxBy { calls++; it.length })
    println(calls)

    var visited = ""
    println(arrayOf("short", "longest", "equal!!").maxBy {
        calls++
        visited += it + ";"
        it.length
    })
    println(calls)
    println(visited)
    println(arrayOf(3, 1, 4, 2).maxBy { -it })
    println(arrayOf("b", "a", "c").maxBy { it })
    println(arrayOf("aa", "bbbb", "cccc").maxBy { Rank(it.length) })
    println(projectedLongest(arrayOf("a", "long", "same")))
    println(arrayOf<String?>("a", null, "bb").maxBy { it?.length ?: 10 } == null)
    val selector: (String) -> Int = { it.length }
    println(arrayOf("x", "yyy", "zz").maxBy(selector))
    println(earlyReturn(arrayOf("go", "stop", "later")))
    try {
        arrayOf("a", "b").maxBy { if (it == "b") throw IllegalStateException("selector") else it.length }
        println("missing selector exception")
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}
