// DIFF_EXPECT_STDERR_EMPTY

fun name(value: Any): String? = value::class.simpleName
fun main() { println(name(1..2)) }
