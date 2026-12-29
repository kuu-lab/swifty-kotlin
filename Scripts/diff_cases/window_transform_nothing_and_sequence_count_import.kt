import kotlin.sequences.count

fun attempt(label: String, block: () -> Unit) {
    try {
        block()
        println("$label: no error")
    } catch (e: IllegalStateException) {
        println("$label: ${e.message}")
    }
}

fun main() {
    println(sequenceOf(1, 2, 3).count())
    println(sequenceOf(1, 2, 3).count { it > 1 })

    attempt("sequence windowed") {
        val windows: Sequence<String?> = sequenceOf(1, 2, 3).windowed(2) { error("windowed") }
        println(windows.toList())
    }
    attempt("sequence windowed named") {
        val windows: Sequence<String?> = sequenceOf(1, 2, 3).windowed(2, transform = { error("named") })
        println(windows.toList())
    }
    attempt("sequence windowed all args") {
        val windows: Sequence<String?> = sequenceOf(1, 2, 3).windowed(2, 1, true) { error("all args") }
        println(windows.toList())
    }
    attempt("sequence chunked") {
        val chunks: Sequence<String?> = sequenceOf(1, 2, 3).chunked(2) { error("chunked") }
        println(chunks.toList())
    }
    attempt("list windowed") {
        val windows: List<String?> = listOf(1, 2, 3).windowed(2) { error("list windowed") }
        println(windows)
    }
    attempt("list chunked") {
        val chunks: List<String?> = listOf(1, 2, 3).chunked(2) { error("list chunked") }
        println(chunks)
    }

    val early = sequenceOf(1, 2, 3).windowed(2) { window ->
        if (window.first() == 1) return@windowed "first"
        error("rest")
    }
    println(early.first())
    attempt("return then throw") {
        println(early.toList())
    }
}
