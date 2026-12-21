import kotlin.reflect.*
import kotlin.reflect.full.memberExtensionFunctions
import kotlin.reflect.KClass
import kotlin.reflect.typeOf
import kotlin.reflect.full.starProjectedType

fun String.decorate(prefix: String = ">", vararg suffixes: String): String =
    prefix + this + suffixes.joinToString()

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
    println(typeOf<List<Nothing?>>())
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
class C : P(), I1, I2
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
    record(C::class.supertypes.size)
    record(SubI::class.supertypes.size)
    record(Int::class.supertypes.size)
    record(List::class.supertypes.size)
    record(C::class.supertypes)
    record(Int::class.supertypes)
    record(SubI::class.supertypes)
    record(Outer::class.nestedClasses.map { it.simpleName })
    record(WithComp::class.nestedClasses.map { it.simpleName })
    record(C::class.visibility)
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

fun main() {
    caseCallByToTypedArray()
    caseKClassSupertypesAndCallableFlags()
    val extension = String::decorate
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
    typedContextMemberExtension()
    primitiveValueClassExtension()
    println("[type_of_nothing_kotlin_name]")
    caseTypeOfNothingKotlinName()
}
