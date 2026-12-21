// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-jar

private val officialLanguageJarResults = mutableListOf<String>()

private fun <T> observeLanguageJarOfficial(actual: T) {
    val text = actual.toString()
    officialLanguageJarResults.add(text)
    println(text)
}

private fun caseAnnotatedCatchParameterPreservesExceptionBinding() {
    try {
        error("caught")
    } catch (@Suppress("SwallowedException") exception: IllegalStateException) {
        observeLanguageJarOfficial(exception.message)
    }
}

private fun caseContextualFunctionTypeAnnotationsCompileAndRunOnJvm() {
    val f: context(String) () -> String = context(a: String) fun() = a
    observeLanguageJarOfficial(f("O"))
}

fun parse(input: String): String =
    input.takeIf { it.isNotEmpty() }
        ?: "empty"

private fun caseMultilineElvisAfterTrailingLambda() {
    observeLanguageJarOfficial(parse("value"))
    observeLanguageJarOfficial(parse(""))
    val filter: (String, (String) -> Boolean) -> String? = String::takeIf
    observeLanguageJarOfficial(filter("reference") { it.isNotEmpty() })
    observeLanguageJarOfficial(filter("reference") { it.isEmpty() })
}

fun main() {
    println("[annotatedCatchParameterPreservesExceptionBinding]")
    officialLanguageJarResults.clear()
    caseAnnotatedCatchParameterPreservesExceptionBinding()
    check(officialLanguageJarResults == listOf(
        "caught"
    ))
    println("[contextualFunctionTypeAnnotationsCompileAndRunOnJvm]")
    officialLanguageJarResults.clear()
    caseContextualFunctionTypeAnnotationsCompileAndRunOnJvm()
    check(officialLanguageJarResults == listOf(
        "O"
    ))
    println("[multilineElvisAfterTrailingLambda]")
    officialLanguageJarResults.clear()
    caseMultilineElvisAfterTrailingLambda()
    check(officialLanguageJarResults == listOf(
        "value", "empty", "reference", "null"
    ))
}
