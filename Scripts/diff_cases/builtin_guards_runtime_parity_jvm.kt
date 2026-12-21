// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve strict JVM class output and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.uuid.ExperimentalUuidApi

private fun <T> observeDeclarationParity(results: MutableList<String>, item: T) {
    val text = item.toString()
    results.add(text)
    println(text)
}

private fun caseExperimentalUuidAnnotation() {
    val results = mutableListOf<String>()
    val marker = ExperimentalUuidApi()
    observeDeclarationParity(results, marker is Annotation)
    check(results == listOf(
        "true"
    ))
}

var messages = 0
fun message(): Any { messages++; return "lazy null check" }
private fun caseCheckNotNullVariants() {
    val results = mutableListOf<String>()
    val value: String? = "value"
    observeDeclarationParity(results, checkNotNull(value).length)
    observeDeclarationParity(results, checkNotNull(value) { message() }.length)
    observeDeclarationParity(results, messages)
    try { checkNotNull(null as String?) }
    catch (failure: IllegalStateException) { observeDeclarationParity(results, failure.message) }
    try { checkNotNull(null as String?) { message() } }
    catch (failure: IllegalStateException) { observeDeclarationParity(results, failure.message) }
    observeDeclarationParity(results, messages)
    check(results == listOf(
        "5", "5", "0", "Required value was null.",
        "lazy null check", "1"
    ))
}

private fun caseCharIsDefined() {
    val results = mutableListOf<String>()
    observeDeclarationParity(results, 'A'.isDefined())
    observeDeclarationParity(results, '\u0378'.isDefined())
    observeDeclarationParity(results, '\uD800'.isDefined())
    check(results == listOf(
        "true", "false", "true"
    ))
}

fun main() {
    println("[experimental_uuid_annotation]")
    caseExperimentalUuidAnnotation()
    println("[check_not_null_variants]")
    caseCheckNotNullVariants()
    println("[char_is_defined]")
    caseCharIsDefined()
}
