// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

import kotlin.reflect.KClass
import kotlin.reflect.KParameter
import kotlin.reflect.full.findAnnotation
import kotlin.reflect.full.memberProperties

import kotlin.reflect.full.findAnnotations
import kotlin.jvm.JvmRepeatable

private val officialAnnotationsResults = mutableListOf<String>()

private fun <T> observeAnnotationsOfficial(actual: T) {
    val text = actual.toString()
    officialAnnotationsResults.add(text)
    println(text)
}

@Repeatable annotation class Tag(val value: String)
@Tag("one") @Tag("two") class Marked {
    @get:Tag("get1") @get:Tag("get2") var value = 1
}
@Tag("fun1") @Tag("fun2") fun tagged(@Tag("p1") @Tag("p2") value: Int): Int = value
@Target(AnnotationTarget.PROPERTY) @Repeatable annotation class PropertyTag(val value: Int)
@PropertyTag(3) @PropertyTag(4) val top = 1
@Tag("single") class Single
private fun caseM12RepeatableAnnotationsAndReflection() {
    val tags = Marked::class.findAnnotations<Tag>()
    observeAnnotationsOfficial(tags.size); observeAnnotationsOfficial(tags[0].value); observeAnnotationsOfficial(tags[1].value)
    observeAnnotationsOfficial(Marked::class.annotations.size)
    observeAnnotationsOfficial(Marked::class.java.getAnnotationsByType(Tag::class.java).size)
    val f = ::tagged; observeAnnotationsOfficial(f.findAnnotations<Tag>()[1].value)
    observeAnnotationsOfficial(f.parameters[0].findAnnotations<Tag>()[0].value)
    observeAnnotationsOfficial(::top.findAnnotations<PropertyTag>()[1].value)
    observeAnnotationsOfficial(Single::class.findAnnotations<Tag>()[0].value)
}

@Target(AnnotationTarget.CLASS) annotation class Tags(val value: Array<ExplicitTag>, val note: String = "custom")
@Target(AnnotationTarget.CLASS) @Repeatable @JvmRepeatable(Tags::class) annotation class ExplicitTag(val value: Int)
@ExplicitTag(1) @ExplicitTag(2) class ExplicitMarked
@Target(AnnotationTarget.ANNOTATION_CLASS) annotation class MetaTags(val value: Array<MetaTag>)
@Target(AnnotationTarget.CLASS) @JvmRepeatable(MetaTags::class) annotation class MetaTag
@MetaTag @MetaTag annotation class MetaMarked
private fun caseM12ExplicitRepeatableContainer() {
    val tags = ExplicitMarked::class.findAnnotations<ExplicitTag>()
    observeAnnotationsOfficial(tags.size); observeAnnotationsOfficial(tags[0].value); observeAnnotationsOfficial(tags[1].value)
    val javaTags = ExplicitMarked::class.java.getAnnotationsByType(ExplicitTag::class.java)
    observeAnnotationsOfficial(javaTags.size); observeAnnotationsOfficial(javaTags[1].value)
}

@Retention(AnnotationRetention.RUNTIME)
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION, AnnotationTarget.FIELD, AnnotationTarget.PROPERTY_GETTER, AnnotationTarget.VALUE_PARAMETER)
annotation class Label(val text: String, val count: Int = 2 * 3)
enum class Kind { ONE, TWO }
annotation class Details(val label: Label, val kind: Kind, val numbers: IntArray, val type: KClass<*>, val types: Array<KClass<*>>)
@Label("box", 42)
@Details(Label("nested"), Kind.TWO, [1, 2, 3], Box::class, [Int::class, Box::class])
class Box(@field:Label("field") @get:Label("getter") var value: Int)
@Label("function") fun m11Tagged(@Label("parameter") n: Int): Int = n
private fun caseM11AnnotationConstantsAndReflection() {
    observeAnnotationsOfficial(Box::class.annotations.size)
    val label = Box::class.findAnnotation<Label>()!!
    observeAnnotationsOfficial(label.text); observeAnnotationsOfficial(label.count)
    val details = Box::class.findAnnotation<Details>()!!
    observeAnnotationsOfficial(details.label.text); observeAnnotationsOfficial(details.kind); observeAnnotationsOfficial(details.numbers[1]); observeAnnotationsOfficial(details.type.simpleName); observeAnnotationsOfficial(details.types[0].simpleName)
    observeAnnotationsOfficial(Box::class.memberProperties.size)
    observeAnnotationsOfficial(::m11Tagged.annotations.size)
    observeAnnotationsOfficial(Box::class.java.getAnnotation(Label::class.java)!!.text)
}

@Target(AnnotationTarget.PROPERTY) annotation class M11PropertyTag(val name: String)
annotation class M11Tags(vararg val names: String = ["default"])
@M11Tags class DefaultMarked
object Constants { init { observeAnnotationsOfficial("UNEXPECTED INIT") }; const val NUMBER = 42 }
@M11PropertyTag("top") val m11PropertyTop = 1
class M11PropertyBox { @M11PropertyTag("member") var value = 2 }
@M11Tags(names = ["one", "two"]) class M11Marked
private fun caseM11PropertyAnnotationsAndVarargs() {
    observeAnnotationsOfficial(::m11PropertyTop.findAnnotation<M11PropertyTag>()!!.name)
    observeAnnotationsOfficial(M11PropertyBox::value.findAnnotation<M11PropertyTag>()!!.name)
    val tags = M11Marked::class.findAnnotation<M11Tags>()!!
    observeAnnotationsOfficial(tags.names.size); observeAnnotationsOfficial(tags.names[0]); observeAnnotationsOfficial(tags.names[1])
    observeAnnotationsOfficial(DefaultMarked::class.findAnnotation<M11Tags>()!!.names[0]); observeAnnotationsOfficial(Constants.NUMBER)
}

fun main() {
    caseReflectionParameterNames()
    println("[m12RepeatableAnnotationsAndReflection]")
    officialAnnotationsResults.clear()
    caseM12RepeatableAnnotationsAndReflection()
    check(officialAnnotationsResults == listOf(
        "2", "one", "two", "2", "2", "fun2",
        "p1", "4", "single"
    ))
    println("[m12ExplicitRepeatableContainer]")
    officialAnnotationsResults.clear()
    caseM12ExplicitRepeatableContainer()
    check(officialAnnotationsResults == listOf(
        "2", "1", "2", "2", "2"
    ))
    println("[m11AnnotationConstantsAndReflection]")
    officialAnnotationsResults.clear()
    caseM11AnnotationConstantsAndReflection()
    check(officialAnnotationsResults == listOf(
        "2", "box", "42", "nested", "TWO", "2", "Box", "Int", "1", "1", "box"
    ))
    println("[m11PropertyAnnotationsAndVarargs]")
    officialAnnotationsResults.clear()
    caseM11PropertyAnnotationsAndVarargs()
    check(officialAnnotationsResults == listOf(
        "top", "member", "2", "one", "two", "default", "42"
    ))

    println("[m17_narrow_annotation_constants]")
    caseM17NarrowAnnotationConstants()
}

@Retention(AnnotationRetention.RUNTIME)
annotation class M17Narrow(val c: Char = '界', val b: Byte = -128, val s: Short = 32767, val chars: CharArray = ['A', '界'])
@M17Narrow class M17Sample
const val M17LETTER: Char = '界'
private fun caseM17NarrowAnnotationConstants() {
    val a = M17Sample::class.annotations[0] as M17Narrow
    println(a.c); println(a.b); println(a.s); println(a.chars[1]); println(M17LETTER)
}


fun named(value: Int, text: String? = null): Int = value
class Counter { fun add(delta: Int): Int = delta }
private fun caseReflectionParameterNames() {
    val reference = ::named
    println(reference.name)
    println(reference.parameters[0].name)
    println(reference.parameters[1].name)
    val parameter: KParameter = reference.parameters[1]
    println(parameter.name)
    println(parameter.index)
    println(parameter.isOptional)
    val unbound = Counter::add
    println(unbound.parameters[0].name)
    println(unbound.parameters[1].name)
    println((Counter()::add).parameters[0].name)
}
