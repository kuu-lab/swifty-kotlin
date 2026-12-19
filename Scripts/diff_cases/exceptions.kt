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

private fun caseAutoCloseableFactory() {
    var closed = 0
    val resource: AutoCloseable = AutoCloseable {
        closed = closed + 1
        println("closed:" + closed)
    }
    resource.close()
    println("after-close:" + closed)
    AutoCloseable {
        println("use-close")
    }.use {
        println("use-body")
    }
}

private fun caseNullableAutoCloseableUse() {
    var closed = 0
    val missing: AutoCloseable? = null
    val missingResult = missing.use { resource ->
        if (resource == null) "missing" else "bad"
    }
    println(missingResult)
    println("closed:" + closed)

    val present: AutoCloseable? = AutoCloseable {
        closed = closed + 1
        println("closed:" + closed)
    }
    val presentResult = present.use { resource ->
        if (resource == null) "bad" else "present"
    }
    println(presentResult)
    println("after:" + closed)
}

private fun caseBufferedReaderAutoCloseableUse(): String? {
    return "buffered\n".byteInputStream().bufferedReader().use { it.readLine() }
}

private class ThrowingResource(private val throwOnClose: Boolean) : AutoCloseable {
    override fun close() {
        if (throwOnClose) throw IllegalStateException("close")
    }
}

private fun caseAutoCloseableCloseFinallyExceptions() {
    try {
        ThrowingResource(false).use {
            throw IllegalStateException("primary-only")
        }
    } catch (e: Throwable) {
        println(e.message)
        println(e.suppressedExceptions.size)
    }

    try {
        ThrowingResource(true).use {
            throw IllegalStateException("primary")
        }
    } catch (e: Throwable) {
        println(e.message)
        println(e.suppressedExceptions.size)
        println(e.suppressedExceptions[0].message)
    }

    try {
        ThrowingResource(true).use { "body" }
    } catch (e: Throwable) {
        println(e.message)
        println(e.suppressedExceptions.size)
    }
}

fun main() {
    println("[caught_exception_class] ${caseCaughtExceptionClass()}")
    println("[catch_finally_order] ${caseCatchAndFinallyOrder()}")
    println("[nested_try_finally_inner_before_outer_catch]")
    caseNestedTryFinallyInnerBeforeOuterCatch()
    println("[throwing_call_in_catch_body_runs_finally_before_outer_catch]")
    caseThrowingCallInCatchBodyRunsFinallyBeforeOuterCatch()
    println("[auto_closeable_factory]")
    caseAutoCloseableFactory()
    println("[nullable_auto_closeable_use]")
    caseNullableAutoCloseableUse()
    println("[buffered_reader_auto_closeable_use] ${caseBufferedReaderAutoCloseableUse()}")
    println("[auto_closeable_close_finally_exceptions]")
    caseAutoCloseableCloseFinallyExceptions()
}
