import java.math.BigDecimal

fun main() {
    println(BigDecimal("1.5"))
    println(BigDecimal(1.5))
    println(BigDecimal(0.1))
    println(BigDecimal(1.0))
    println(BigDecimal(-0.0))
    println(BigDecimal(1e20))
    check(BigDecimal("0.000").pow(0) == BigDecimal.ONE)
    check(BigDecimal("12.34").pow(0) == BigDecimal.ONE)
    check(BigDecimal("1.5").pow(2).toString() == "2.25")
    check(BigDecimal("0E+1").toEngineeringString() == "0.00E+3")
    check(BigDecimal("0E+2").toEngineeringString() == "0.0E+3")
    check(BigDecimal("0E+3").toEngineeringString() == "0E+3")
    check(BigDecimal("0E-7").toEngineeringString() == "0.0E-6")
    check(BigDecimal("0E-8").toEngineeringString() == "0.00E-6")
    check(BigDecimal("0.00").toEngineeringString() == "0.00")
    try {
        BigDecimal(Double.NaN)
        println("missing non-finite error")
    } catch (_: NumberFormatException) {
        println("non-finite rejected")
    }
}
