// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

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

fun main() {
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
}
