// DIFF_WASM

private fun caseSuccessPayloads() {
    println("[success_payloads]")
    val empty = Result.success<String?>(null)
    println(empty.isSuccess && !empty.isFailure)
    println(empty.getOrThrow() == null && empty.exceptionOrNull() == null)

    val throwable = IllegalArgumentException("value")
    val payload = Result.success<Throwable>(throwable)
    println(payload.isSuccess && !payload.isFailure)
    println(payload.getOrThrow() === throwable && payload.exceptionOrNull() == null)
}

private fun caseFailure() {
    println("[failure]")
    val throwable = IllegalArgumentException("failure")
    val failure = Result.failure<String?>(throwable)
    println(!failure.isSuccess && failure.isFailure)
    println(failure.getOrNull() == null && failure.exceptionOrNull() === throwable)
    try {
        failure.getOrThrow()
        println("No exception")
    } catch (caught: IllegalArgumentException) {
        println(caught === throwable)
    }
}

fun main() {
    caseSuccessPayloads()
    caseFailure()
}
