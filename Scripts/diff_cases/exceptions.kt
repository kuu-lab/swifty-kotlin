import java.util.ArrayDeque

fun caseCaughtExceptionClass(): String = try {
    throw IllegalArgumentException("bad input")
} catch (failure: IllegalArgumentException) {
    failure.javaClass.simpleName
}

private fun caseMigratedPlatformCallResultsCarryJvmCheckNotNullMessage() {
    val dq = ArrayDeque<Int>()
    try {
        println(dq.poll())
    } catch (e: NullPointerException) {
        println("poll:${e.message}")
    }
    try {
        println(dq.peek())
    } catch (e: NullPointerException) {
        println("peek:${e.message}")
    }
    try {
        val v: Int = dq.pollFirst()
        println(v)
    } catch (e: NullPointerException) {
        println("pollFirst:${e.message}")
    }
}

private fun caseMigratedPlatformLocalAndBangKeepPlainNpe() {
    val dq = ArrayDeque<Int>()
    val parked = dq.pollFirst()
    try {
        val v: Int = parked
        println(v)
    } catch (e: NullPointerException) {
        println("parked:${e.message}")
    }
    val bare: Int? = null
    try {
        println(bare!!)
    } catch (e: NullPointerException) {
        println("bang:${e.message}")
    }
}

private fun caseMigratedPollAndPeekLeaveDequeThrowingNoSuchElement() {
    val dq = ArrayDeque<Int>()
    dq.poll()
    try {
        println(dq.element())
    } catch (e: Throwable) {
        println("element:${e::class.simpleName}")
    }
    dq.peek()
    try {
        println(dq.removeFirst())
    } catch (e: Throwable) {
        println("removeFirst:${e::class.simpleName}")
    }
    try {
        println(dq.remove())
    } catch (e: Throwable) {
        println("remove:${e::class.simpleName}")
    }
    try {
        println(dq.pop())
    } catch (e: Throwable) {
        println("pop:${e::class.simpleName}")
    }
    val strings = ArrayDeque<String>()
    println("str-poll:${strings.poll()}")
    try {
        println(strings.element())
    } catch (e: Throwable) {
        println("str-element:${e::class.simpleName}")
    }
}

private fun caseCatchSiblingDiscriminationBasic() {
    try {
        try {
            throw IllegalStateException("unrelated boom")
        } catch (e: NumberFormatException) {
            println("WRONGLY caught IllegalStateException as NumberFormatException")
        }
    } catch (e: IllegalStateException) {
        println("correctly propagated to outer IllegalStateException catch: ${e.message}")
    }
}

private fun caseCatchSiblingDiscriminationMultiClause() {
    try {
        throw NoSuchElementException("empty")
    } catch (e: UnsupportedOperationException) {
        println("wrong: caught as UnsupportedOperationException")
    } catch (e: NoSuchElementException) {
        println("correct: caught as NoSuchElementException: ${e.message}")
    } catch (e: Throwable) {
        println("wrong: fell through to Throwable catch-all")
    }

    try {
        throw IndexOutOfBoundsException("index 5")
    } catch (e: IllegalArgumentException) {
        println("wrong: caught as IllegalArgumentException")
    } catch (e: IndexOutOfBoundsException) {
        println("correct: caught as IndexOutOfBoundsException: ${e.message}")
    }
}

private fun caseIsOperatorSiblingDiscrimination() {
    val e: Throwable = IllegalStateException("x")
    println(e is NumberFormatException)
    println(e is IllegalStateException)
    println(e is RuntimeException)
    println(e is Exception)
    println(e is Throwable)
}

open class ClassCastSiblingDiscriminationAnimal
class ClassCastSiblingDiscriminationDog : ClassCastSiblingDiscriminationAnimal()
class ClassCastSiblingDiscriminationCat : ClassCastSiblingDiscriminationAnimal()

private fun caseClassCastSiblingDiscrimination() {
    val animal: ClassCastSiblingDiscriminationAnimal = ClassCastSiblingDiscriminationDog()
    try {
        val cat = animal as ClassCastSiblingDiscriminationCat
        println("wrong: cast succeeded: ${cat}")
    } catch (e: NumberFormatException) {
        println("wrong: ClassCastException wrongly caught as NumberFormatException")
    } catch (e: ClassCastException) {
        println("correct: caught as ClassCastException")
    }
}

inline fun <reified T> reifiedInlineCastCaughtRuntimeReifiedCast(value: Any?): T {
    return value as T
}

private fun caseReifiedInlineCastCaughtRuntime() {
    try {
        reifiedInlineCastCaughtRuntimeReifiedCast<String>(42)
    } catch (e: ClassCastException) {
        println("caught")
    }
}

inline fun <reified T> reifiedInlineCastSuccessRuntimeReifiedCast(value: Any?): T {
    return value as T
}

private fun caseReifiedInlineCastSuccessRuntime() {
    try {
        println(reifiedInlineCastSuccessRuntimeReifiedCast<String>("hello"))
    } catch (e: Exception) {
        println("unexpected: ${e.message}")
    }
}

inline fun <T> inlineLambdaCastCaughtRuntimeRunIt(block: () -> T): T {
    return block()
}

private fun caseInlineLambdaCastCaughtRuntime() {
    try {
        inlineLambdaCastCaughtRuntimeRunIt<String> {
            val x: Any? = 42
            x as String
        }
    } catch (e: ClassCastException) {
        println("caught")
    }
}

inline fun inlineFunctionTryCatchExpandedLambdaTryOrInt(default: Int, block: () -> Int): Int =
    try { block() } catch (e: Exception) { default }

private fun caseInlineFunctionTryCatchExpandedLambda() {
    println(inlineFunctionTryCatchExpandedLambdaTryOrInt(-4) { "x".toInt() })
    println(inlineFunctionTryCatchExpandedLambdaTryOrInt(-4) { "12".toInt() })
}

inline fun <T> inlineFunctionInternalCatchLambdaExceptionRunIt(block: () -> T): T {
    return try {
        block()
    } catch (e: Exception) {
        println("caught: ${e.message}")
        throw e
    }
}

private fun caseInlineFunctionInternalCatchLambdaException() {
    try {
        inlineFunctionInternalCatchLambdaExceptionRunIt {
            "x".toInt()
        }
    } catch (e: Exception) {
        println("outer: ${e.message}")
    }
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
    println("[catch_sibling_discrimination_basic]")
    caseCatchSiblingDiscriminationBasic()
    println("[migrated_platform_call_results_carry_jvm_check_not_null_message]")
    caseMigratedPlatformCallResultsCarryJvmCheckNotNullMessage()
    println("[migrated_platform_local_and_bang_keep_plain_npe]")
    caseMigratedPlatformLocalAndBangKeepPlainNpe()
    println("[migrated_poll_and_peek_leave_deque_throwing_no_such_element]")
    caseMigratedPollAndPeekLeaveDequeThrowingNoSuchElement()
    println("[catch_sibling_discrimination_multi_clause]")
    caseCatchSiblingDiscriminationMultiClause()
    println("[is_operator_sibling_discrimination]")
    caseIsOperatorSiblingDiscrimination()
    println("[class_cast_sibling_discrimination]")
    caseClassCastSiblingDiscrimination()
    println("[reified_inline_cast_caught_runtime]")
    caseReifiedInlineCastCaughtRuntime()
    println("[reified_inline_cast_success_runtime]")
    caseReifiedInlineCastSuccessRuntime()
    println("[inline_lambda_cast_caught_runtime]")
    caseInlineLambdaCastCaughtRuntime()
    println("[inline_function_try_catch_expanded_lambda]")
    caseInlineFunctionTryCatchExpandedLambda()
    println("[inline_function_internal_catch_lambda_exception]")
    caseInlineFunctionInternalCatchLambdaException()
    println("[caught_exception_class] ${caseCaughtExceptionClass()}")
    println("[catch_finally_order] ${caseCatchAndFinallyOrder()}")
}
