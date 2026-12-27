// KUU-2011: public BigInteger type and existing arithmetic remain compatible.
package consumer

import java.math.BigInteger

private fun render(value: BigInteger): String = value.toString()

fun main() {
    val zero: BigInteger = BigInteger.ZERO
    check(zero.bitLength() == 0 && zero.bitCount() == 0)
    val minusOne = BigInteger("-1")
    check(minusOne.bitLength() == 0 && minusOne.bitCount() == 0)
    val minusThree = BigInteger("-3")
    check(minusThree.bitLength() == 2 && minusThree.bitCount() == 1)
    val wide = BigInteger("18446744073709551616")
    check(wide.bitLength() == 65 && wide.bitCount() == 1)
    val negativeWide = BigInteger("-18446744073709551616")
    check(negativeWide.bitLength() == 64 && negativeWide.bitCount() == 64)
    println(render(zero))
    println(render(BigInteger.valueOf(0L)))
    println(BigInteger.ONE.multiply(zero))
    println(zero.multiply(zero))
    println(zero.multiply(BigInteger.valueOf(-3L)))
    println(BigInteger.valueOf(-3L).multiply(zero))
    println(BigInteger.ONE)
    println(BigInteger.ONE.multiply(BigInteger.ONE))
    println(BigInteger.valueOf(-3L).multiply(BigInteger.valueOf(2L)))
    println(BigInteger.valueOf(12L).multiply(BigInteger.valueOf(34L)))
    println(render(zero))
}
