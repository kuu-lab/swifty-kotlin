private class Sample(private val n: Int) : Number() {
    override fun toByte(): Byte = n.toByte()
    override fun toShort(): Short = n.toShort()
    override fun toInt(): Int = n
    override fun toLong(): Long = n.toLong()
    override fun toFloat(): Float = n.toFloat()
    override fun toDouble(): Double = n.toDouble()
}
private fun <T : Number> values(n: T): String =
    "${n.toByte()}:${n.toShort()}:${n.toInt()}:${n.toLong()}:${n.toFloat()}:${n.toDouble()}"
fun main() {
    val n: Number = Sample(65537)
    println(values(n))
    println(values(Sample(-129)))
    println(values(42))
    val bound: () -> Int = n::toInt
    println(bound())
}
