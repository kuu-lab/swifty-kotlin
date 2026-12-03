// DIFF_JVM
inline fun <reified T> materialize(): T =
    (if (null is T) "nullable" else "non-null") as T

fun localFallback(value: String?) = value ?: materialize()

fun <T> maybe(value: T): T? = value

fun callFallback(value: String?) = maybe(value) ?: materialize()

fun main() {
    println(localFallback(null))
    println(callFallback(null))
    println(localFallback("present"))
    println(materialize<String?>())
}
