private class Custom : Throwable(message = "base", cause = null) {
    override val message: String get() = "custom"
}
fun main() {
    val cause = Throwable("cause")
    val values = listOf(Throwable(), Throwable(message = "message"), Throwable(cause = cause),
        Throwable(message = "both", cause = cause), Throwable(message = null), Throwable(cause = null), Custom())
    for (value in values) println("${value.message}:${value.cause === cause}:${value.cause?.message}")
    val thrown = Throwable("throw", cause)
    try { throw thrown } catch (caught: Throwable) { println("${caught === thrown}:${caught.cause === cause}") }
}
