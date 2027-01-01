import kotlin.text.toFloatOrNull as parseSingle
import kotlin.text.toDoubleOrNull as parseDouble

fun malformed(value: String) {
    val single = value.parseSingle()
    val double = value.parseDouble()
    println(single == null && double == null)
}

fun bits(value: String) {
    println(value.parseSingle()!!.toRawBits())
    println(value.parseDouble()!!.toRawBits())
}

fun main() {
    malformed("")
    malformed(" \t\n")
    malformed("1_0")
    malformed("1e+")
    malformed("0x1.2")
    malformed("NaNF")
    malformed("infinity")
    malformed("\u00a0123")
    malformed("1\u2003")
    malformed("１")
    malformed("1😀")
    bits("\t+1.25f\n")
    bits("-.5D")
    bits("0x1.8p+2F")
    bits("-0.0")
    bits("-1e-9999")
    bits("NaN")
    bits("-NaN")
    bits("+Infinity")
    bits("-Infinity")
    bits("1e40")
    bits("1e9999")
}
