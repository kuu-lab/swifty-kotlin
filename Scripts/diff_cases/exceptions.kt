fun caseCaughtExceptionClass(): String = try {
    throw IllegalArgumentException("bad input")
} catch (failure: IllegalArgumentException) {
    failure.javaClass.simpleName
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

private fun caseMigratedCatchNoWhenBranchMatchedException() {
    try {
        throw NoWhenBranchMatchedException("missing")
    } catch (e: NoWhenBranchMatchedException) {
        println("no-when")
    }

    try {
        throw NoWhenBranchMatchedException()
    } catch (e: RuntimeException) {
        println("runtime")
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

fun kuu995RequireString(value: String?): String = value!!
fun kuu995RequireInt(value: Int?): Int = value!!

private fun caseKuu995NonNullAssertionCatch() {
    try {
        val x: String? = null
        x!!
        println("unreachable String")
    } catch (e: NullPointerException) {
        println("NPE caught")
    }

    try {
        val x: Int? = null
        println(x!!)
        println("unreachable Int")
    } catch (e: Exception) {
        println("E caught: " + (e is NullPointerException))
    } catch (t: Throwable) {
        println("wrong fallback")
    }

    try {
        val x: Int? = null
        println(x!!)
    } catch (t: Throwable) {
        println("T caught: " + (t is NullPointerException))
    }

    try {
        val x: Int? = null
        x!!
        println("unreachable standalone Int")
    } catch (e: IllegalArgumentException) {
        println("wrong sibling")
    } catch (e: NullPointerException) {
        println("Int NPE caught")
    } catch (e: Exception) {
        println("wrong superclass")
    }

    try {
        println(kuu995RequireString(null))
    } catch (e: NullPointerException) {
        println("String function caught")
    }

    try {
        println(kuu995RequireInt(null))
    } catch (e: NullPointerException) {
        println("Int function caught")
    }

    try {
        try {
            val x: Int? = null
            x!!
            println("unreachable nested")
        } catch (e: IllegalArgumentException) {
            println("wrong nested sibling")
        } finally {
            println("inner finally")
        }
    } catch (e: NullPointerException) {
        println("outer NPE caught")
    } finally {
        println("outer finally")
    }

    val text: String? = "ok"
    val number: Int? = 42
    println(text!!)
    println(number!!)
    println("end")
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
    println("[catch_sibling_discrimination_multi_clause]")
    caseCatchSiblingDiscriminationMultiClause()
    println("[is_operator_sibling_discrimination]")
    caseIsOperatorSiblingDiscrimination()
    println("[class_cast_sibling_discrimination]")
    caseClassCastSiblingDiscrimination()
    println("[reified_inline_cast_caught_runtime]")
    caseReifiedInlineCastCaughtRuntime()
    println("[migrated_catch_no_when_branch_matched_exception]")
    caseMigratedCatchNoWhenBranchMatchedException()
    println("[reified_inline_cast_success_runtime]")
    caseReifiedInlineCastSuccessRuntime()
    println("[inline_lambda_cast_caught_runtime]")
    caseInlineLambdaCastCaughtRuntime()
    println("[inline_function_try_catch_expanded_lambda]")
    caseInlineFunctionTryCatchExpandedLambda()
    println("[inline_function_internal_catch_lambda_exception]")
    caseInlineFunctionInternalCatchLambdaException()
    println("[kuu995_non_null_assertion_catch]")
    caseKuu995NonNullAssertionCatch()
    println("[caught_exception_class] ${caseCaughtExceptionClass()}")
    println("[catch_finally_order] ${caseCatchAndFinallyOrder()}")
}
