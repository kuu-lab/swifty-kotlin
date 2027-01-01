fun successValue(value: Int): Int = value + 20
fun failureValue(error: Throwable): Int = if (error.message == "failure") -20 else -99

fun throughCallbacks(value: Result<Int>, success: (Int) -> Int, failure: (Throwable) -> Int): Int =
    value.fold(onFailure = failure, onSuccess = success)

fun early(value: Result<Int>): Int {
    value.fold(onFailure = { return -10 }, onSuccess = { return it + 10 })
    return 0
}

fun main() {
    val original = IllegalStateException("failure")
    val success = Result.success(7)
    val failure = Result.failure<Int>(original)
    println(success.fold({ it + 1 }, { -1 }))
    println(failure.fold(onFailure = ::failureValue, onSuccess = ::successValue))
    println(throughCallbacks(success, ::successValue, ::failureValue))
    println(throughCallbacks(failure, ::successValue, ::failureValue))

    var calls = 0
    val offset = 3
    println(success.fold(
        onFailure = { calls += 100; -1 },
        onSuccess = { calls += 1; it + offset }
    ))
    println(failure.fold(
        onFailure = { calls += 10; if (it === original) -offset else -99 },
        onSuccess = { calls += 1000; it + offset }
    ))
    println(calls)

    val thrown = IllegalArgumentException("callback")
    try {
        success.fold(onFailure = { -1 }, onSuccess = { throw thrown })
        println(false)
    } catch (caught: Throwable) {
        println(caught === thrown)
    }
    try {
        failure.fold(onSuccess = { it }, onFailure = { throw thrown })
        println(false)
    } catch (caught: Throwable) {
        println(caught === thrown)
    }
    println(early(success))
    println(early(failure))
}
