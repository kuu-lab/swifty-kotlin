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

fun main() {
    println("[generic_overload] ${caseGenericOverload()}")
    println("[vararg_upcast] ${caseVarargUpcast()}")
    println("[elvis_generic_inference] ${caseElvisGenericInference()}")
}
