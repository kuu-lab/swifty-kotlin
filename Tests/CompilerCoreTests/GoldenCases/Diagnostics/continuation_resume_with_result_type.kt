package golden.diagnostics

import kotlin.coroutines.Continuation

fun resumeWithMatchingResult(continuation: Continuation<Int>, result: Result<Int>) {
    continuation.resumeWith(result)
}

fun resumeWithMismatchedResult(continuation: Continuation<Int>, result: Result<String>) {
    continuation.resumeWith(result)
}
