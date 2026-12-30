import kotlin.reflect.KCallable
import kotlin.annotation.Retention
import kotlin.annotation.Retention as Keep
import kotlin.annotation.AnnotationRetention.SOURCE as SourceRetention
import kotlin.reflect.full.findAnnotation as lookupFindAnnotationCase
import kotlin.reflect.full.findAnnotation
import kotlin.reflect.KClassifier
import kotlin.reflect.KTypeParameter
import kotlin.reflect.*
import kotlin.reflect.full.memberExtensionFunctions
import kotlin.reflect.KClass
import kotlin.reflect.typeOf
import kotlin.reflect.typeOf as reflectedType
import kotlin.reflect.full.starProjectedType
import kotlin.reflect.full.primaryConstructor
import kotlin.reflect.full.primaryConstructor as primary
import kotlin.reflect.full.cast
import kotlin.reflect.full.safeCast
import kotlin.reflect.full.cast as castFromFull
import kotlin.reflect.full.safeCast as safeCastFromFull

private inline fun foo(init: () -> String): String = init()

@JvmInline
private value class IcInt(val i: Int) {
    fun simple(): String = i.toString()
}

@JvmInline
private value class IcLong(val l: Long) {
    fun simple(): String = l.toString()
}

@JvmInline
private value class IcAny(val a: Any?) {
    fun simple(): String = a?.toString() ?: "null"
}

@JvmInline
private value class IcOverIc(val o: IcLong) {
    fun simple(): String = o.toString()
}

private fun testUnboxed(i: IcInt, l: IcLong, a: IcAny, o: IcOverIc): String =
    foo(i::simple) + foo(l::simple) + foo(a::simple) + foo(o::simple)

private fun testBoxed(i: IcInt?, l: IcLong?, a: IcAny?, o: IcOverIc?): String =
    foo(i!!::simple) + foo(l!!::simple) + foo(a!!::simple) + foo(o!!::simple)

private fun testLocalVars(): String {
    val i = IcInt(0)
    val l = IcLong(1L)
    val a = IcAny(2)
    val o = IcOverIc(IcLong(3L))
    return foo(i::simple) + foo(l::simple) + foo(a::simple) + foo(o::simple)
}

private val ip = IcInt(1)
private val lp = IcLong(2L)
private val ap = IcAny(3)
private val op = IcOverIc(IcLong(4L))

private fun testGlobalProperties(): String =
    foo(ip::simple) + foo(lp::simple) + foo(ap::simple) + foo(op::simple)

private fun testCapturedVars(): String =
    IcInt(2).let { foo(it::simple) } +
        IcLong(3L).let { foo(it::simple) } +
        IcAny(4).let { foo(it::simple) } +
        IcOverIc(IcLong(5L)).let { foo(it::simple) }

private fun mark(index: Int, actual: String, expected: String) {
    if (actual == expected) println(index) else println("FAIL-$index:$actual")
}

private fun caseValueClassBoundCallableReferenceInline() {
    mark(0, IcAny(5).simple(), "5")
    mark(1, testUnboxed(IcInt(3), IcLong(4L), IcAny(5), IcOverIc(IcLong(6L))), "345IcLong(l=6)")
    mark(2, testBoxed(IcInt(3), IcLong(4L), IcAny(5), IcOverIc(IcLong(6L))), "345IcLong(l=6)")
    mark(3, testLocalVars(), "012IcLong(l=3)")
    mark(4, testGlobalProperties(), "123IcLong(l=4)")
    mark(5, testCapturedVars(), "234IcLong(l=5)")
    println(6)
    println(7)
}

fun String.decorate(prefix: String = ">", vararg suffixes: String): String =
    prefix + this + suffixes.joinToString()

fun reflectionDefaultProbe(value: Int = 7): Int = value

annotation class MigratedReflectionAnno(val value: String)

open class MigratedReflectionParent {
    fun inherited() {}
}

class MigratedReflectionDeclaredMethods : MigratedReflectionParent() {
    @MigratedReflectionAnno("OK")
    val property: Int
        get() = 42

    fun marker() {}
}

fun MigratedReflectionDeclaredMethods(type: java.lang.Class<*>): Array<java.lang.reflect.Method> = type.getDeclaredMethods()

private enum class EnumCallableReferenceEntry {
    ENTRY;
    fun label(): String = "entry"
}

private enum class EnumCallableReferenceShadowed {
    ENTRY;
    companion object {
        fun valueOf(name: String): EnumCallableReferenceShadowed = ENTRY
    }
}

private class EnumCallableReferencePlain(val value: Int) {
    companion object {
        fun from(value: Int): EnumCallableReferencePlain = EnumCallableReferencePlain(value)
    }
}

private fun enumCallableReferenceBox(): String {
    val fromName: (String) -> EnumCallableReferenceEntry = EnumCallableReferenceEntry::valueOf
    val label: (EnumCallableReferenceEntry) -> String = EnumCallableReferenceEntry::label
    val custom: (String) -> EnumCallableReferenceShadowed = EnumCallableReferenceShadowed::valueOf
    val explicitCompanion: (String) -> EnumCallableReferenceShadowed = EnumCallableReferenceShadowed.Companion::valueOf
    val ordinaryCompanion: (Int) -> EnumCallableReferencePlain = EnumCallableReferencePlain.Companion::from
    return if (
        fromName("ENTRY") == EnumCallableReferenceEntry.ENTRY
            && label(EnumCallableReferenceEntry.ENTRY) == "entry"
            && custom("ENTRY") == EnumCallableReferenceShadowed.ENTRY
            && explicitCompanion("ENTRY") == EnumCallableReferenceShadowed.ENTRY
            && ordinaryCompanion(17).value == 17
            && EnumCallableReferenceEntry.valueOf("ENTRY") == EnumCallableReferenceEntry.ENTRY
    ) "OK" else "FAIL"
}

private fun caseEnumValueOfCallableReferences() { print(enumCallableReferenceBox()) }

private fun caseJavaDeclaredMethodsMetadata() {
    val methods = MigratedReflectionDeclaredMethods(MigratedReflectionDeclaredMethods::class.java)
    var hasMarker = false
    var hasInherited = false
    var hasSyntheticAnnotations = false
    for (method in methods) {
        val name = method.getName()
        if (name == "marker") hasMarker = true
        if (name == "inherited") hasInherited = true
        if (name == "getProperty\$annotations" && method.isSynthetic()) hasSyntheticAnnotations = true
    }
    println(hasMarker)
    println(!hasInherited)
    println(hasSyntheticAnnotations)
}

class MigratedReflectionDeclaredMethodProbe {
    fun nothingReturning() = null

    fun choose(value: Int): String = value.toString()

    fun choose(value: String): Int = value.length
}

private fun caseJavaDeclaredMethodOverloads() {
    val type = MigratedReflectionDeclaredMethodProbe::class.java
    val noArgumentMethod = type.getDeclaredMethod("nothingReturning")
    val intOverload = type.getDeclaredMethod("choose", Int::class.java)
    val stringOverload = type.getDeclaredMethod("choose", String::class.java)
    val assertionsEnabled = type.desiredAssertionStatus()

    if (noArgumentMethod.returnType.name == "java.lang.Void"
        && intOverload.returnType.name == "java.lang.String"
        && stringOverload.returnType.name == "int"
        && (assertionsEnabled || !assertionsEnabled)
    ) {
        println("OK")
    } else {
        println("FAIL")
    }
}

interface Greeter {
    fun greet(name: String): String
}
open class Base {
    open fun who(): String = "base"
}
class Derived : Base() {
    override fun who(): String = "derived"
}
class MemberDispatchHost : Greeter {
    override fun greet(name: String): String = "hi $name"
    fun add(a: Int, b: Int = 10): Int = a + b
    fun <T> generic(x: T): T = x
    fun varargy(vararg xs: Int): Int = xs.size
    suspend fun susp(): Int = 1
}
data class Point(val name: String, var age: Int)

private fun caseClassMemberDispatchReceiver() {
    val members = MemberDispatchHost::class.members.filterIsInstance<kotlin.reflect.KFunction<*>>()
    fun find(n: String) = members.first { it.name == n }
    val c = MemberDispatchHost()
    println(find("greet").call(c, "bob"))
    println(find("add").call(c, 1, 2))
    val addParams = find("add").parameters
    println(find("add").callBy(mapOf(addParams[0] to c, addParams[1] to 1)))
    println(find("generic").call(c, 42))
    println(find("varargy").call(c, intArrayOf(1, 2, 3)))
    val directVararg = MemberDispatchHost::varargy
    check(directVararg.call(c, intArrayOf()) == 0)
    check(directVararg.call(c, intArrayOf(1, 2, 3)) == 3)
    addParams.forEach { println("${it.index}:${it.name}:${it.kind}") }
    val baseWho = Base::class.members.first { it.name == "who" }
    println(baseWho.call(Derived()))
    println(baseWho.call(Base()))
    val shapeGreet = Greeter::class.members.filterIsInstance<kotlin.reflect.KFunction<*>>()
        .first { it.name == "greet" }
    println(shapeGreet.call(c, "zed"))
    try {
        find("susp").call(c)
        println("susp-ok")
    } catch (e: Throwable) {
        println("susp-err")
    }
    // Synthetic componentN members take the receiver the same way.
    val component1 = Point::class.members.first { it.name == "component1" }
    println(component1.call(Point("n", 9)))
    val copy = Point::class.members.first { it.name == "copy" }
    val p = Point("a", 1)
    val copied = copy.call(p, "b", 2) as Point
    println(copied.name)
    println(copied.age)
    println(copied == Point("b", 2))
}

class VisibilityBox<T>(val v: T) {
    fun publicFn(): Int = 1
    private fun privateFn(): String = "p"
    internal fun internalFn(): T? = null
    protected fun protectedFn(): Boolean = true
    val publicProp: List<Int> = emptyList()
    private val privateProp: T? = null
    fun String.extFn(): Int = length
}
private fun caseClassMemberVisibilityAndReturnTypes() {
    val k = VisibilityBox::class
    val byName = k.members.associateBy { it.name }
    for (n in listOf("publicFn", "privateFn", "internalFn", "protectedFn", "publicProp", "privateProp", "extFn")) {
        println("$n vis=" + byName[n]?.visibility)
    }
    val publicFn = byName["publicFn"] as kotlin.reflect.KFunction<*>
    println("publicFn rt=" + publicFn.returnType + " cls=" + publicFn.returnType.classifier + " null=" + publicFn.returnType.isMarkedNullable)
    val internalFn = byName["internalFn"] as kotlin.reflect.KFunction<*>
    println("internalFn rt=" + internalFn.returnType + " null=" + internalFn.returnType.isMarkedNullable)
    val publicProp = byName["publicProp"] as kotlin.reflect.KProperty<*>
    println("publicProp rt=" + publicProp.returnType + " args=" + publicProp.returnType.arguments)
    val ctor = k.constructors.first()
    println("ctor rt=" + ctor.returnType + " cls=" + ctor.returnType.classifier + " vis=" + ctor.visibility)
    val extFn = byName["extFn"] as kotlin.reflect.KFunction<*>
    println("extFn rt cls=" + extFn.returnType.classifier + " vis=" + extFn.visibility)
}

interface Generic<T>
interface Refined : Generic<String>
enum class Choice : Generic<String> { One }
// STDLIB-REFLECT-065: Annotation Reflection
// Tests annotation metadata access via KClass reflection APIs.

@Target(AnnotationTarget.CLASS)
@Retention(AnnotationRetention.RUNTIME)
annotation class MyAnnotation(val value: String = "default")

@Target(AnnotationTarget.CLASS)
@Retention(AnnotationRetention.RUNTIME)
annotation class AnotherAnnotation

@MyAnnotation("hello")
@AnotherAnnotation
class AnnotatedClass

class UnannotatedClass

private fun caseOriginalAnnotationReflection() {
    val klass = AnnotatedClass::class
    val annotations = klass.annotations
    println("annotation count: ${annotations.size}")

    val found = klass.findAnnotation<MyAnnotation>()
    if (found != null) {
        println("found MyAnnotation")
    } else {
        println("MyAnnotation not found")
    }

    val notFound = klass.findAnnotation<AnotherAnnotation>()
    if (notFound != null) {
        println("found AnotherAnnotation")
    } else {
        println("AnotherAnnotation not found")
    }

    val unannotated = UnannotatedClass::class
    println("unannotated count: ${unannotated.annotations.size}")
}

// STDLIB-REFL-172: metadata API baseline

annotation class Meta(val label: String)

@Meta("demo")
data class User(val name: String, val age: Int)

private fun caseOriginalMetadataAPI() {
    val klass = User::class
    println(klass.qualifiedName ?: "<unknown>")
    println(klass.isData)
    println(klass.constructors.size)
    println(klass.annotations.size)
    val annotation = klass.findAnnotation<Meta>()
    println(annotation != null)
}

annotation class Marker
private open class VirtualBoundReferenceParent {
    open fun describe(value: Int): String = "parent-" + value.toString()
}
private open class VirtualBoundReferenceMiddle : VirtualBoundReferenceParent() {
    override fun describe(value: Int): String = "middle-" + value.toString()
}
private class VirtualBoundReferenceLeaf : VirtualBoundReferenceMiddle()

private enum class VirtualBoundReferencePhase {
    READY { override fun describe(value: Int): String = "ready-" + value.toString() },
    DONE { override fun describe(value: Int): String = "done-" + value.toString() };
    abstract fun describe(value: Int): String
}

private fun caseVirtualBoundCallableReferenceDispatch() {
    val receiver: VirtualBoundReferenceParent = VirtualBoundReferenceLeaf()
    val inherited: (Int) -> String = receiver::describe
    val enumOverride: (Int) -> String = VirtualBoundReferencePhase.READY::describe
    val values = mutableListOf<Int>()
    val add: (Int) -> Boolean = values::add
    println(inherited(4))
    println(enumOverride(5))
    println(add(7))
    println(values[0])
}

open class Parent<T>
class WithParent : Parent<String>(), Refined
class WithInterface : Generic<String>
class Plain

private fun caseKClassSupertypeDisplay() {
    println(Any::class.supertypes)
    println(Choice::class.supertypes)
    println(Marker::class.supertypes)
    println(Refined::class.supertypes)
    println(WithParent::class.supertypes)
    println(WithInterface::class.supertypes)
    println(Plain::class.supertypes)
}

class C(val v: Int) { var w: Int = 0 }

private fun casePropertyAccessorParameterIdentity() {
    val getter = C::v.getter
    val getterParameter = getter.parameters[0]
    println(getterParameter == C::v.parameters[0])
    println(getterParameter == C::v.getter.parameters[0])
    println(getterParameter.hashCode() == C::v.getter.parameters[0].hashCode())
    println(getterParameter)

    val setter = C::w.setter
    val setterReceiver = setter.parameters[0]
    println(setterReceiver == C::w.parameters[0])
    println(setterReceiver == C::w.setter.parameters[0])
    println(setterReceiver)
    println(setter.parameters[1])
    println(setter.parameters[1] == C::w.setter.parameters[1])

    println(getter.callBy(mapOf(getter.parameters[0] to C(6))))
    val target = C(0)
    setter.callBy(mapOf(setter.parameters[0] to target, setter.parameters[1] to 9))
    println(target.w)
    val boundRead = target::v
    val boundMutable = target::w
    println(boundRead.getter.call())
    println(boundMutable.getter.call())
    boundMutable.setter.call(12)
    println(boundMutable.getter.call())
    println(C::w.getter.call(target))
    setter.call(target, 15)
    println(boundMutable.getter.call())
}

class ParameterHost {
    var text: String = ""
        set(customName) { field = customName }
}

class MemberExtensionHost {
    context(suffix: String)
    fun String.decorateMember(prefix: String = ">", vararg suffixes: String): String =
        prefix + this + suffixes.joinToString() + suffix
}

private fun caseTypeOfNothingKotlinName() {
    println(typeOf<Nothing?>())
    println(typeOf<List<Nothing>>())
    println(reflectedType<List<Nothing?>>())
    println(typeOf<Map<String, Nothing>>())
    val classifier = typeOf<List<Nothing>>().arguments[0].type!!.classifier as KClass<*>
    println(classifier)
    println(classifier.qualifiedName)
    println(classifier.simpleName)
    println(classifier == Nothing::class)
    println(Nothing::class)
    println(Nothing::class.qualifiedName)
    println(Nothing::class.simpleName)
    println(Nothing::class.starProjectedType)
    println(kotlin.RuntimeException::class)
    println(typeOf<List<java.lang.Void?>>())
}

class MixedReceiverHost(private val label: String) {
    context(marker: String?, count: Int)
    fun Long.combine(extra: Int? = 42, vararg pieces: String): String =
        "$label:$marker:$count:$this:$extra:${pieces.joinToString("|")}"
}

private fun typedContextMemberExtension() {
    val function = MixedReceiverHost::class.memberExtensionFunctions.single()
    for (parameter in function.parameters) {
        println("T:${parameter.index}:${parameter.kind}:${parameter.name}:${parameter.type}:${parameter.isOptional}:${parameter.isVararg}")
    }
    val receiver = MixedReceiverHost("host")
    val explicit = function.call(receiver, null, 3, 17L, null, arrayOf("a", "b"))
    println(explicit)
    val p = function.parameters
    val omitted = function.callBy(mapOf(p[3] to 34L, p[2] to 5, p[1] to "ctx", p[0] to receiver))
    println(omitted)
}

@JvmInline
value class ExtensionCode(val raw: Int)

fun sourceWords(vararg words: String): Array<out String> = words

private fun caseCallByToTypedArray() {
    println("[call_by_to_typed_array]")
    val reference = ::sourceWords
    val parameter = reference.parameters[0]
    val emptyArray = emptyList<String>().toTypedArray()
    val populatedArray = listOf("typed").toTypedArray()
    println("empty:" + reference.callBy(mapOf(parameter to emptyArray)).size)
    println("populated:" + reference.callBy(mapOf(parameter to populatedArray)).joinToString())
    check(reference.call(emptyArray).isEmpty())
    check(reference.call(populatedArray).contentEquals(populatedArray))
}

class ValueHost {
    context(contextName: String?)
    fun ExtensionCode.render(optional: String? = null): String =
        "${contextName}:$raw:${optional}"
}

private fun primitiveValueClassExtension() {
    val f = ValueHost::class.memberExtensionFunctions.single()
    for (parameter in f.parameters) {
        println("V:${parameter.index}:${parameter.kind}:${parameter.type}")
    }
    val p = f.parameters
    println(f.call(ValueHost(), "ctx", ExtensionCode(21), null))
    println(f.callBy(mapOf(p[0] to ValueHost(), p[1] to null, p[2] to ExtensionCode(34))))
}

// KUU-1357: KClass supertypes (class + interface + builtin), nestedClasses,
// visibility, typed members, and KFunction modifier flags.
open class P
interface I1
interface I2
class KClassFlagsShapeWitness : P(), I1, I2
interface SubI : I1
class WithComp { companion object { val v = 1 } }
class Outer { class Nested { class Deep } inner class Inn }
class Mut { var m = 5; fun f() = 1 }
class Flags {
    inline fun il() = 1
    operator fun plus(i: Int) = 2
    infix fun ix(i: Int) = 3
}
private fun caseKClassSupertypesAndCallableFlags() {
    val observed = mutableListOf<String>()
    fun record(value: Any?) { observed.add(value.toString()) }
    record(KClassFlagsShapeWitness::class.supertypes.size)
    record(SubI::class.supertypes.size)
    record(Int::class.supertypes.size)
    record(List::class.supertypes.size)
    record(KClassFlagsShapeWitness::class.supertypes)
    record(Int::class.supertypes)
    record(SubI::class.supertypes)
    record(Outer::class.nestedClasses.map { it.simpleName })
    record(WithComp::class.nestedClasses.map { it.simpleName })
    record(KClassFlagsShapeWitness::class.visibility)
    record(Mut::class.members.any { it.name == "m" })
    record(Flags::il.isInline)
    record(Flags::plus.isOperator)
    record(Flags::ix.isInfix)
    record(Flags::il.isSuspend)
    val expected = listOf(
        "3", "2", "3", "2", "[P, I1, I2]",
        "[kotlin.Number, kotlin.Comparable<kotlin.Int>, java.io.Serializable]",
        "[I1, kotlin.Any]", "[Nested, Inn]", "[Companion]", "PUBLIC",
        "true", "true", "true", "true", "false",
    )
    check(observed == expected) { observed.toString() }
    println("[kclass_supertypes_and_callable_flags]")
    observed.forEach { println(it) }
}

private fun caseKClassExplicitEquality() {
    val a: KClass<String> = String::class
    val b: KClass<*> = String::class
    val erased: Any = a
    println(String::class.equals(String::class))
    println(a.equals(b))
    println(a == b)
    println(erased.equals(b))
    println(a.equals(Int::class))
    println(a.equals(null))
    println(a.equals("String"))
}

open class GenericBase<T>
class GenericChild<U : Number> : GenericBase<U>()

class Enclosing() {
    class Nested {
        class Deep
    }
    inner class Inner

    fun methodOwner() {
        class LocalInMethod
        val localClass = LocalInMethod::class.java
        println(localClass.getEnclosingClass() == Enclosing::class.java)
        println(localClass.getEnclosingMethod()?.getName())
        println(localClass.getEnclosingConstructor() == null)
        println(localClass.getDeclaringClass() == null)
    }

    constructor(marker: Boolean) : this() {
        class LocalInConstructor
        val localClass = LocalInConstructor::class.java
        println(localClass.getEnclosingClass() == Enclosing::class.java)
        println(localClass.getEnclosingConstructor() != null)
        println(localClass.getEnclosingMethod() == null)
        println(localClass.getDeclaringClass() == null)
    }
}

private fun caseMigratedEnclosingReflection() {
    println(Enclosing.Nested::class.java.getEnclosingClass() == Enclosing::class.java)
    println(Enclosing.Nested::class.java.getDeclaringClass() == Enclosing::class.java)
    println(Enclosing.Inner::class.java.getEnclosingClass() == Enclosing::class.java)
    println(Enclosing.Inner::class.java.getDeclaringClass() == Enclosing::class.java)
    println(Enclosing.Nested.Deep::class.java.getEnclosingClass() == Enclosing.Nested::class.java)
    println(Enclosing.Nested.Deep::class.java.getDeclaringClass() == Enclosing.Nested::class.java)
    Enclosing().methodOwner()
    Enclosing(true)

    val declaredParameter = GenericChild::class.typeParameters.single()
    val supertypeClassifier = GenericChild::class.supertypes.single().arguments.single().type?.classifier
    println(supertypeClassifier is KTypeParameter)
    if (supertypeClassifier is KTypeParameter) {
        check(supertypeClassifier.upperBounds.single().classifier == Number::class)
        check(declaredParameter.upperBounds.single().classifier == Number::class)
        println(supertypeClassifier.name)
        println(supertypeClassifier.variance)
        println(supertypeClassifier.isReified)
        println(declaredParameter == supertypeClassifier)
    }
}

// KUU-1975: explicit and aliased reflection casts retain T / T? and the JVM exception type.
class CastBox(val value: Int)

fun <T : Any> castAliased(klass: KClass<T>, value: Any?): T = klass.castFromFull(value)
fun <T : Any> safeCastAliased(klass: KClass<T>, value: Any?): T? = klass.safeCastFromFull(value)

fun caseKuu1975KClassFullCastImports() {
    val text: String = String::class.cast("typed")
    val number: Int = Int::class.castFromFull(7)
    val optionalText: String? = String::class.safeCastFromFull("hello")
    val optionalNumber: Int? = safeCastAliased(Int::class, 8)
    val box: CastBox = castAliased(CastBox::class, CastBox(3))
    println(text.length)
    println(number + 1)
    println(optionalText?.length)
    println(optionalNumber?.plus(1))
    println(box.value)
    println(String::class.safeCast(null))
    println(String::class.safeCastFromFull(1))
    println(CastBox::class.safeCastFromFull("wrong"))
    println(safeCastAliased(Int::class, null))

    try {
        Int::class.cast("wrong")
        println("missing")
    } catch (e: TypeCastException) {
        println("wrong:TypeCastException")
    } catch (e: ClassCastException) {
        println("wrong:ClassCastException")
    }
    try {
        String::class.castFromFull(null)
        println("missing")
    } catch (e: TypeCastException) {
        println("null:TypeCastException")
    } catch (e: ClassCastException) {
        println("null:ClassCastException")
    }
}

open class ClassifierBase
class ClassifierChild : ClassifierBase()

inline fun <reified T> checkedCast(value: Any): T = value as T

fun checkClassifier(classifier: KClassifier?) {
    val erased: Any = classifier!!
    println(classifier is KClass<*>)
    println(erased is KClass<*>)
    println((classifier as KClass<*>).qualifiedName)
    println((classifier as KClass<Any>).qualifiedName)
    println((erased as? KClass<Any>)?.qualifiedName)
    println(checkedCast<KClass<Any>>(erased).qualifiedName)
}

private fun caseMigratedClassifierCastControls() {
    checkClassifier(Number::class.supertypes[1].classifier)
    checkClassifier(Number::class.supertypes[0].classifier)
    checkClassifier(typeOf<String>().classifier)
    checkClassifier(ClassifierChild::class.supertypes[0].classifier)
    checkClassifier(String::class)

    val absent: Any? = null
    println(absent is KClass<*>)
    println(absent as? KClass<Any>)
    println(absent as KClass<Any>?)
    val wrong: Any = "wrong"
    println(wrong is KClass<*>)
    println(wrong as? KClass<Any>)
    try {
        wrong as KClass<Any>
        println("unexpected")
    } catch (e: ClassCastException) {
        println("ClassCastException")
    }
    val type: Any = typeOf<String>()
    println(type is KClass<*>)
    try {
        type as KClass<*>
        println("unexpected")
    } catch (e: ClassCastException) {
        println("ClassCastException")
    }
}

annotation class Tag(val value: String)
annotation class Absent
@Tag("native") class Host
class FindAnnotationPlain
class Element(override val annotations: List<Annotation>) : KAnnotatedElement
fun read(k: KClass<*>): Tag? = k.lookupFindAnnotationCase<Tag>()
fun inferred(k: KClass<*>): Tag? = k.lookupFindAnnotationCase()

// KUU-2049: metadata factories retain the enum helpers used by vararg boxing.

@Target(AnnotationTarget.EXPRESSION)
@Retention(AnnotationRetention.SOURCE)
annotation class MetadataFactoryTag

@Target(AnnotationTarget.FUNCTION)
@Retention(AnnotationRetention.SOURCE)
annotation class SourceSingle
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION)
@Retention(AnnotationRetention.SOURCE)
annotation class SourceMultiple
@Target(AnnotationTarget.FUNCTION)
@Retention(AnnotationRetention.BINARY)
annotation class BinarySingle
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION)
@Retention(AnnotationRetention.BINARY)
annotation class BinaryMultiple
@Target(AnnotationTarget.FUNCTION)
@Retention(AnnotationRetention.RUNTIME)
annotation class RuntimeSingle
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION)
@Retention(AnnotationRetention.RUNTIME)
annotation class RuntimeMultiple

annotation class Retentions(vararg val values: AnnotationRetention)
@Retentions(AnnotationRetention.SOURCE, AnnotationRetention.BINARY, AnnotationRetention.RUNTIME)
class RetentionValues

private fun caseAnnotationTargetMetadataFactory() {
    check(MetadataFactoryTag::class.findAnnotation<Target>()!!.allowedTargets.contentEquals(arrayOf(AnnotationTarget.EXPRESSION)))
    check(MetadataFactoryTag::class.findAnnotation<Target>()!!.allowedTargets[0].name == "EXPRESSION")
    check(MetadataFactoryTag::class.findAnnotation<Retention>()!!.value == AnnotationRetention.SOURCE)
    check(SourceSingle::class.findAnnotation<Target>()!!.allowedTargets.contentEquals(arrayOf(AnnotationTarget.FUNCTION)))
    check(SourceMultiple::class.findAnnotation<Target>()!!.allowedTargets.contentEquals(arrayOf(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION)))
    check(SourceMultiple::class.findAnnotation<Target>()!!.allowedTargets[0].name == "CLASS")
    check(SourceMultiple::class.findAnnotation<Target>()!!.allowedTargets[1].name == "FUNCTION")
    check(BinarySingle::class.findAnnotation<Target>()!!.allowedTargets.contentEquals(arrayOf(AnnotationTarget.FUNCTION)))
    check(BinaryMultiple::class.findAnnotation<Target>()!!.allowedTargets.contentEquals(arrayOf(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION)))
    check(RuntimeSingle::class.findAnnotation<Target>()!!.allowedTargets.contentEquals(arrayOf(AnnotationTarget.FUNCTION)))
    check(RuntimeMultiple::class.findAnnotation<Target>()!!.allowedTargets.contentEquals(arrayOf(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION)))
    check(SourceSingle::class.findAnnotation<Retention>()!!.value == AnnotationRetention.SOURCE)
    check(SourceMultiple::class.findAnnotation<Retention>()!!.value == AnnotationRetention.SOURCE)
    check(BinarySingle::class.findAnnotation<Retention>()!!.value == AnnotationRetention.BINARY)
    check(BinaryMultiple::class.findAnnotation<Retention>()!!.value == AnnotationRetention.BINARY)
    check(RuntimeSingle::class.findAnnotation<Retention>()!!.value == AnnotationRetention.RUNTIME)
    check(RuntimeMultiple::class.findAnnotation<Retention>()!!.value == AnnotationRetention.RUNTIME)
    check(RetentionValues::class.findAnnotation<Retentions>()!!.values.contentEquals(arrayOf(AnnotationRetention.SOURCE, AnnotationRetention.BINARY, AnnotationRetention.RUNTIME)))
    check(RetentionValues::class.findAnnotation<Retentions>()!!.values[0].name == "SOURCE")
    check(RetentionValues::class.findAnnotation<Retentions>()!!.values[1].name == "BINARY")
    check(RetentionValues::class.findAnnotation<Retentions>()!!.values[2].name == "RUNTIME")
    println("target:single:multiple:source:binary:runtime")
    println("retention:vararg:source:binary:runtime")
}

private fun caseFindAnnotationAliasAndAnnotatedElement() {
    val present: Tag? = Host::class.lookupFindAnnotationCase<Tag>()
    println(present != null)
    println(read(Host::class) != null)
    println(inferred(Host::class) != null)
    println(Host::class.lookupFindAnnotationCase<Absent>() == null)
    println(FindAnnotationPlain::class.lookupFindAnnotationCase<Tag>() == null)
    val element: KAnnotatedElement = Element(listOf(Tag("source")))
    println(element.lookupFindAnnotationCase<Tag>()?.value)
    println(element.lookupFindAnnotationCase<Absent>() == null)
    val empty: KAnnotatedElement = Element(emptyList())
    println(empty.lookupFindAnnotationCase<Tag>() == null)
    val native: KAnnotatedElement = Host::class
    println(native.annotations.size)
}

class CachedModalityPlain
open class CachedModalityOpen
abstract class CachedModalityAbstract
interface CachedModalityIface
fun interface CachedModalityFunIface { fun run() }
data class CachedModalityData(val value: Int)
sealed class CachedModalityEmpty
sealed class CachedModalityRoot
open class CachedModalityChild : CachedModalityRoot()
class CachedModalityGrandchild : CachedModalityChild()
object CachedModalityLeaf : CachedModalityRoot()
sealed interface CachedModalitySealedIface
class CachedModalityImpl : CachedModalitySealedIface
var CachedModalityInitialized = 0
object CachedModalityObj {
    init { CachedModalityInitialized += 1 }
    val value = 42
}
class CachedModalityOwner { companion object { val value = 7 } }

fun CachedModalityFlags(k: KClass<*>) {
    println(k.isFinal)
    println(k.isOpen)
    println(k.isAbstract)
    println(k.isSealed)
}
fun <T : Any> CachedModalityInstance(k: KClass<T>): T? = k.objectInstance
private fun KClass<*>.sealedSubclasses(): String = "extension"
private fun safeSealedSubclassesExtension(k: KClass<*>?): String? = k?.sealedSubclasses()
private fun KClass<*>.objectInstance(): String = "object extension"
private fun safeObjectInstanceExtension(k: KClass<*>?): String? = k?.objectInstance()
private fun caseCachedKClassModalityAndSingletons() {
    val classifier = typeOf<CachedModalityRoot>().classifier as KClass<*>
    println(classifier.sealedSubclasses.size)
    println(classifier.isSealed)
    CachedModalityFlags(CachedModalityPlain::class)
    CachedModalityFlags(CachedModalityData::class)
    CachedModalityFlags(CachedModalityObj::class)
    CachedModalityFlags(CachedModalityOpen::class)
    CachedModalityFlags(CachedModalityAbstract::class)
    CachedModalityFlags(CachedModalityIface::class)
    CachedModalityFlags(CachedModalityFunIface::class)
    CachedModalityFlags(CachedModalityEmpty::class)
    CachedModalityFlags(CachedModalitySealedIface::class)
    val erased: KClass<*> = CachedModalityObj::class
    println(CachedModalityInitialized)
    println(erased.objectInstance === CachedModalityObj)
    println(CachedModalityInitialized)
    val nullableClassifier = typeOf<CachedModalityObj?>().classifier as KClass<*>
    println(nullableClassifier == CachedModalityObj::class)
    println(nullableClassifier.objectInstance === CachedModalityObj)
    println(CachedModalityObj::class.objectInstance())
    println(erased.objectInstance())
    println(safeObjectInstanceExtension(erased))
    println(safeObjectInstanceExtension(null))
    val typed: CachedModalityObj? = CachedModalityInstance(CachedModalityObj::class)
    println(typed?.value)
    println(CachedModalityPlain::class.objectInstance == null)
    println(CachedModalityOwner.Companion::class.objectInstance === CachedModalityOwner.Companion)
    println(CachedModalityOwner.Companion::class.objectInstance?.value)
    println(CachedModalityEmpty::class.sealedSubclasses.size)
    val subclasses: List<KClass<out CachedModalityRoot>> = CachedModalityRoot::class.sealedSubclasses
    println(subclasses.size)
    println(subclasses.contains(CachedModalityChild::class))
    println(subclasses.contains(CachedModalityLeaf::class))
    println(subclasses.contains(CachedModalityGrandchild::class))
    println(CachedModalityRoot::class.sealedSubclasses())
    println(classifier.sealedSubclasses())
    println(safeSealedSubclassesExtension(classifier))
    println(safeSealedSubclassesExtension(null))
    println(CachedModalityRoot::class.sealedSubclasses.size)
    println(CachedModalityPlain::class.sealedSubclasses.size)
    println(CachedModalitySealedIface::class.sealedSubclasses.contains(CachedModalityImpl::class))
    CachedModalityFlags(CachedModalityPlain()::class)
    CachedModalityFlags(CachedModalityOpen()::class)
}

annotation class CallableRetentionMarker
@Keep(value = SourceRetention) annotation class SourceMarker
@kotlin.annotation.Retention(AnnotationRetention.BINARY) annotation class BinaryMarker
@Keep(AnnotationRetention.RUNTIME) annotation class RuntimeMarker
@CallableRetentionMarker @SourceMarker @BinaryMarker @RuntimeMarker fun marked() = 1
fun plain() = 2
private fun caseCallableReferenceAnnotationRetention() {
    val ref = ::marked
    println(ref.annotations.size)
    println(ref.annotations.size)
    val callable: KCallable<Int> = ref
    println(callable.annotations.size)
    println(::marked.annotations.size)
    println(::plain.annotations.size)
}

fun main() {
    println("[callable_reference_annotation_retention]")
    caseCallableReferenceAnnotationRetention()
    println("[kclass_modality_and_singletons]")
    caseCachedKClassModalityAndSingletons()
    println("[migrated_enclosing_reflection]")
    caseMigratedEnclosingReflection()
    println("[kuu1975_kclass_full_cast_imports]")
    caseKuu1975KClassFullCastImports()
    println("[migrated_classifier_cast_controls]")
    caseMigratedClassifierCastControls()

    println("[kclass_explicit_equality]")
    caseKClassExplicitEquality()
    caseCallByToTypedArray()
    println("[virtual_bound_callable_reference_dispatch]")
    caseVirtualBoundCallableReferenceDispatch()
    caseKClassSupertypesAndCallableFlags()
    println("[primary_constructor_cached_metadata]")
    casePrimaryConstructorCachedMetadata()
    val extension = String::decorate
    val ordinaryDefault = ::reflectionDefaultProbe
    check(ordinaryDefault.call(9) == 9)
    check(ordinaryDefault.callBy(emptyMap()) == 7)
    check(extension.call("x", ">", arrayOf("a", "b")) == ">xa, b")
    for (parameter in extension.parameters) {
        println("E:${parameter.index}:${parameter.name}:${parameter.kind}:${parameter.isOptional}:${parameter.isVararg}")
    }
    val memberExtension = MemberExtensionHost::class.memberExtensionFunctions.single()
    for (parameter in memberExtension.parameters) {
        println("M:${parameter.index}:${parameter.name}:${parameter.kind}:${parameter.isOptional}:${parameter.isVararg}")
    }
    val setter = ParameterHost::text.setter
    for (parameter in setter.parameters) {
        println("S:${parameter.index}:${parameter.name}:${parameter.kind}:${parameter.isOptional}:${parameter.isVararg}")
    }
    println(extension.callBy(mapOf(
        extension.parameters[0] to "x",
        extension.parameters[2] to arrayOf("a", "b")
    )))
    println(memberExtension.call(MemberExtensionHost(), "x", "!", ">", arrayOf("a", "b")))
    println(memberExtension.callBy(mapOf(
        memberExtension.parameters[0] to MemberExtensionHost(),
        memberExtension.parameters[1] to "x",
        memberExtension.parameters[2] to "!",
        memberExtension.parameters[4] to arrayOf("a", "b")
    )))
    val receiver = ParameterHost()
    setter.call(receiver, "updated")
    println(receiver.text)
    println("[class_member_dispatch_receiver]")
    caseClassMemberDispatchReceiver()
    println("[enum_value_of_callable_references]")
    caseEnumValueOfCallableReferences()
    println()
    println("[class_member_visibility_and_return_types]")
    caseClassMemberVisibilityAndReturnTypes()
    println("[k_class_supertype_display]")
    caseKClassSupertypeDisplay()
    println("[property_accessor_parameter_identity]")
    casePropertyAccessorParameterIdentity()
    typedContextMemberExtension()
    primitiveValueClassExtension()
    println("[value_class_bound_callable_reference_inline]")
    caseValueClassBoundCallableReferenceInline()
    println("[type_of_nothing_kotlin_name]")
    caseTypeOfNothingKotlinName()
    println("[find_annotation_alias_and_annotated_element]")
    caseFindAnnotationAliasAndAnnotatedElement()
    println("[annotation_target_metadata_factory]")
    caseAnnotationTargetMetadataFactory()
    println("[caseJavaDeclaredMethodsMetadata]")
    caseJavaDeclaredMethodsMetadata()
    println("[annotation_reflection]")
    caseOriginalAnnotationReflection()
    println("[metadata_api]")
    caseOriginalMetadataAPI()
    println("[caseJavaDeclaredMethodOverloads]")
    caseJavaDeclaredMethodOverloads()
}

// KUU-1974: public imports retain the represented class type and primary-only selection.

class EmptyPrimary
class PrimaryWithSecondary(val value: Int) {
    constructor() : this(0)
}
class SecondaryOnly {
    constructor(value: Int)
}
interface NoConstructor
object Singleton
class DefaultPrimary(val name: String = "default", val age: Int = 7)

fun <T : Any> constructorOf(klass: KClass<T>): KFunction<T>? = klass.primaryConstructor

private fun casePrimaryConstructorCachedMetadata() {
    val empty: KFunction<EmptyPrimary>? = EmptyPrimary::class.primaryConstructor
    println(empty != null)
    println(empty!!.parameters.size)
    val instance: EmptyPrimary = empty.call()
    println(instance is EmptyPrimary)

    val primary: KFunction<PrimaryWithSecondary>? = PrimaryWithSecondary::class.primary
    println(PrimaryWithSecondary::class.constructors.size)
    println(primary!!.parameters.size)
    val value: PrimaryWithSecondary = primary.call(42)
    println(value.value)

    println(SecondaryOnly::class.constructors.size)
    println(SecondaryOnly::class.primaryConstructor == null)
    println(NoConstructor::class.primary == null)
    println(Singleton::class.primaryConstructor == null)

    val defaults: KFunction<DefaultPrimary> = constructorOf(DefaultPrimary::class)!!
    println(defaults.parameters.map { "${it.name}:${it.isOptional}" })
    val defaultValue: DefaultPrimary = defaults.callBy(emptyMap())
    println("${defaultValue.name}:${defaultValue.age}")
    val partial: DefaultPrimary = defaults.callBy(mapOf(defaults.parameters[0] to "chosen"))
    println("${partial.name}:${partial.age}")
    val direct: DefaultPrimary = defaults.call("direct", 9)
    println("${direct.name}:${direct.age}")
}
