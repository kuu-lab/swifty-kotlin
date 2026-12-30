import java.io.ByteArrayOutputStream
import java.io.OutputStream

private fun description(stream: OutputStream): String = stream.toString()
private fun nullableDescription(stream: OutputStream?): String? = stream?.toString()
private fun erasedDescription(value: Any): String = value.toString()

fun main() {
    val output = ByteArrayOutputStream(0)
    println(output.size())
    println(description(output))
    output.write(byteArrayOf(65, -30, -126, -84, 0))
    val snapshot = output.toByteArray()
    println(output.size())
    println(output.toString() == "A€\u0000")
    println(description(output) == output.toString())
    println(nullableDescription(output) == output.toString())
    println(nullableDescription(null) == null)
    println(erasedDescription(output) == output.toString())
    output.reset()
    println(output.size())
    println(snapshot.joinToString(","))
    output.write(byteArrayOf(-61, 40))
    println(output.toString() == "\uFFFD(")
    println(description(output) == output.toString())
    println(erasedDescription(output) == output.toString())
    output.close()
    output.write(66)
    println(output.toString() == "\uFFFD(B")
}
