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

private class ResultHashProbe(val fail: Boolean) {
    var calls = 0

    override fun hashCode(): Int {
        calls++
        if (fail) throw IllegalStateException("result hash")
        return -17
    }
}

private fun caseErasedResultHash() {
    println("[erased_result_hash]")
    val first: Any = Result.success("abc")
    val second: Any = Result.success("abc")
    println(first.hashCode() == "abc".hashCode())
    println(first.hashCode() == second.hashCode())
    val empty: Any = Result.success<String?>(null)
    println(empty.hashCode())

    val exception = IllegalArgumentException("failure")
    val failure: Any = Result.failure<String>(exception)
    val success: Any = Result.success<Throwable>(exception)
    println(failure.hashCode() == exception.hashCode())
    println(success.hashCode() == exception.hashCode())
    val nested: Any = Result.success(Result.success("abc"))
    println(nested.hashCode() == "abc".hashCode())

    val probe = ResultHashProbe(false)
    val wrapped: Any = Result.success(probe)
    println(wrapped.hashCode())
    println(probe.calls)
    val failingProbe = ResultHashProbe(true)
    val wrappedFailure: Any = Result.success(failingProbe)
    try { println(wrappedFailure.hashCode()) }
    catch (e: IllegalStateException) { println(e.message) }
    println(failingProbe.calls)
}

fun main() {
    caseSuccessPayloads()
    caseFailure()
    caseErasedResultHash()
}
