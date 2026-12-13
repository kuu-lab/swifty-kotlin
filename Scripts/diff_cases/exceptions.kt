fun caseCaughtExceptionClass(): String = try {
    throw IllegalArgumentException("bad input")
} catch (failure: IllegalArgumentException) {
    failure.javaClass.simpleName
}

fun caseCatchAndFinallyOrder(): String {
    val events = mutableListOf<String>()
    val result = try {
        events += "try"
        throw IllegalStateException("stop")
    } catch (failure: IllegalStateException) {
        events += failure.javaClass.simpleName
        "caught"
    } finally {
        events += "finally"
    }
    return "$result|${events.joinToString(",")}"
}

fun main() {
    println("[caught_exception_class] ${caseCaughtExceptionClass()}")
    println("[catch_finally_order] ${caseCatchAndFinallyOrder()}")
}
