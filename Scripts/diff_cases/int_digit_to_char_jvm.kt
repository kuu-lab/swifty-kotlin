// DIFF_JVM
fun main() {
    println(7.digitToChar())
    println(10.digitToChar(16))
    println(35.digitToChar(36))

    try {
        10.digitToChar()
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
    try {
        10.digitToChar(10)
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
    try {
        5.digitToChar(1)
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}
