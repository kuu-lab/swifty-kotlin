interface Outcome { val message: String }
class Value(override val message: String) : Outcome
fun execute() {}

fun analyze(run: Boolean): Outcome {
    return if (run) {
        runCatching { execute() }
            .map { Value("success") }
            .getOrElse { Value("failure") }
    } else Value("skipped")
}

fun main() {
    println(analyze(true).message)
    println(analyze(false).message)
}