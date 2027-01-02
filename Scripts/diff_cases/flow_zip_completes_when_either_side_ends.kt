import kotlinx.coroutines.*
import kotlinx.coroutines.channels.*
import kotlinx.coroutines.flow.*

suspend fun report(name: String, block: suspend () -> Any?) {
    val result = try {
        withTimeoutOrNull(2000) { block().toString() } ?: "timeout"
    } catch (e: Exception) {
        "threw ${e.message}"
    }
    println("$name: $result")
}

fun endless(vararg values: Int) = flow {
    for (value in values) emit(value)
    delay(Long.MAX_VALUE)
}

fun main() = runBlocking {
    report("right closes, left suspended") { endless(1, 2).zip(flowOf("x")) { a, b -> "$a$b" }.toList() }
    report("left closes first") { flowOf(1).zip(flow { emit("x"); emit("y"); delay(Long.MAX_VALUE) }) { a, b -> "$a$b" }.toList() }
    report("both close") { flowOf(1, 2).zip(flowOf("x", "y")) { a, b -> "$a$b" }.toList() }
    report("empty right") { endless(1).zip(emptyFlow<String>()) { a, b -> "$a$b" }.toList() }
    report("left never emits, right empty") { endless().zip(emptyFlow<String>()) { a: Int, b: String -> "$a$b" }.toList() }
    report("left never emits, right empty, on Default") {
        withContext(Dispatchers.Default) { endless().zip(emptyFlow<String>()) { a: Int, b: String -> "$a$b" }.toList() }
    }
    report("right completes during transform") {
        endless(1, 2).zip(flowOf("x", "y")) { a, b -> delay(50); "$a$b" }.toList()
    }
    report("right completes during downstream") {
        val seen = mutableListOf<String>()
        endless(1, 2).zip(flowOf("x", "y")) { a, b -> "$a$b" }.collect { delay(50); seen.add(it) }
        seen
    }
    report("left throws") {
        flow { emit(1); throw IllegalStateException("left") }.zip(endless(5, 6)) { a, b -> a + b }.toList()
    }
    report("right throws") {
        endless(1).zip(flow<Int> { emit(5); throw IllegalStateException("right") }) { a, b -> a + b }.toList()
    }
    report("first cancels both") { endless(1).zip(endless(5)) { a, b -> a + b }.first() }
    report("take cancels both") { endless(1, 2).zip(endless(5, 6)) { a, b -> a + b }.take(1).toList() }
    report("transform throws") { endless(1).zip(endless(5)) { _, _ -> throw IllegalStateException("t") }.toList() }
    report("outer cancel") {
        withTimeoutOrNull(100) { endless().zip(endless()) { _: Int, _: Int -> 0 }.toList() }
    }
    println("done")
}
