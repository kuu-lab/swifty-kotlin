// DIFF_JVM
inline fun <reified T> materialize(): T =
    (if (null is T) "nullable" else "non-null") as T

fun localFallback(value: String?) = value ?: materialize()

fun <T> maybe(value: T): T? = value

fun callFallback(value: String?) = maybe(value) ?: materialize()

fun mapFallback(value: Any?) = (value as? Map<Any?, Any?>) ?: emptyMap()

fun main() {
    println(localFallback(null))
    println(callFallback(null))
    println(localFallback("present"))
    println(materialize<String?>())
    println(mapFallback(null).isEmpty())
}
