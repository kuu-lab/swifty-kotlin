// KUU-1597 Sema owner: pin raw multiline String literal and trimIndent extension typing.
fun main() {
    val simple: String = """hello world"""
    val multiline: String = """
        line1
        line2
    """.trimIndent()
}
