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

private fun caseNestedTryFinallyInnerBeforeOuterCatch() {
    try {
        try {
            val any: Any = 42
            val s = any as String
            println(s)
        } finally {
            println("inner finally")
        }
    } catch (e: ClassCastException) {
        println("outer caught")
    }
    println("done")
}

private class ThrowingCallInCatchBodyRunsFinallyBeforeOuterCatchBoom : Exception("boom")

private fun caseThrowingCallInCatchBodyRunsFinallyBeforeOuterCatch() {
    try {
        try {
            throw ThrowingCallInCatchBodyRunsFinallyBeforeOuterCatchBoom()
        } catch (e: ThrowingCallInCatchBodyRunsFinallyBeforeOuterCatchBoom) {
            val any: Any = 7
            val s = any as String
            println(s)
        } finally {
            println("inner finally")
        }
    } catch (e: ClassCastException) {
        println("outer caught")
    }
    println("done")
}

fun main() {
    println("[caught_exception_class] ${caseCaughtExceptionClass()}")
    println("[catch_finally_order] ${caseCatchAndFinallyOrder()}")
    println("[nested_try_finally_inner_before_outer_catch]")
    caseNestedTryFinallyInnerBeforeOuterCatch()
    println("[throwing_call_in_catch_body_runs_finally_before_outer_catch]")
    caseThrowingCallInCatchBodyRunsFinallyBeforeOuterCatch()
}
