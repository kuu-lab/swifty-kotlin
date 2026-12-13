package klibtypeops

private fun trace(value: Any?): Any? {
    println("operand")
    return value
}

private fun traceString(value: String?): String? {
    println("operand")
    return value
}

fun erasedIs(value: Any?): Boolean = trace(value) is String
fun typedIs(value: String?): Boolean = traceString(value) is String
fun notIs(value: Any?): Boolean = trace(value) !is String
fun cast(value: Any?): String = trace(value) as String
fun castNullable(value: Any?): String? = trace(value) as String?
fun safeCast(value: String?): String? = traceString(value) as? String
fun erasedSafeCast(value: Any?): String? = trace(value) as? String
fun assertNotNull(value: String?): String = traceString(value) as String

fun discard(value: Any?, first: Boolean) {
    if (first) trace(value) else trace(null)
}

fun smartCast(value: Any?): String {
    return if (value is String) value else "miss"
}
