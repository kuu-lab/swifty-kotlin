import java.math.BigDecimal

private fun printConcrete(decimal: BigDecimal) {
    println(decimal.toInt())
    println(decimal.toShort())
    println(decimal.toByte())
}

private fun printErased(value: Number) {
    println(value.toInt())
    println(value.toShort())
    println(value.toByte())
}

private fun caseNarrowing() {
    println("[bigdecimal_narrowing]")
    for (text in listOf(
        "127.999", "128.25", "-128.25", "-129.999",
        "32767.99", "32768.01", "-32768.01", "-32769.99",
        "2147483647.5", "2147483648.5", "-2147483648.5", "-2147483649.5",
        "18446744073709551745.999", "-18446744073709551745.999",
        "1.23E+19", "-9.876E+123", "4.56E-18", "-0.01"
    )) {
        println(text)
        val decimal = BigDecimal(text)
        printConcrete(decimal)
        printErased(decimal)
    }
}

fun main() {
    caseNarrowing()
}
