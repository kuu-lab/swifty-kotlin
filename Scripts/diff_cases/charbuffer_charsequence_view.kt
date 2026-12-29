import java.nio.CharBuffer

private fun view(): CharBuffer {
    val buffer = CharBuffer.wrap("abcdef".toCharArray())
    buffer.position(1)
    buffer.limit(5)
    return buffer
}

private fun <T : CharSequence> genericFirst(value: T): Char = value[0]

private fun <T : CharBuffer> absoluteFirst(value: T): Char = value[0]

private fun outOfRange(sequence: CharSequence, index: Int): String =
    try { sequence[index].toString() } catch (e: IndexOutOfBoundsException) { "out of range" }

private fun absolute(buffer: CharBuffer, index: Int): String =
    try { buffer.get(index).toString() } catch (e: IndexOutOfBoundsException) { "out of range" }

private fun probeViews(label: String, buffer: CharBuffer) {
    val sequence: CharSequence = buffer
    for (index in -1..3) println("$label $index ${absolute(buffer, index)} ${outOfRange(sequence, index)}")
    println("$label ${buffer.position()} ${buffer.limit()} ${buffer.capacity()} $sequence")
}

fun main() {
    val buffer = view()
    val sequence: CharSequence = buffer

    println("${sequence.length} ${buffer.length} ${sequence.lastIndex}")
    println("${buffer[0]} ${buffer[1]} ${buffer.get(4)} ${absoluteFirst(buffer)}")
    println("${sequence[0]} ${sequence.get(3)} ${genericFirst(buffer)} ${buffer.first()} ${buffer.last()}")
    println("${outOfRange(sequence, -1)} ${outOfRange(sequence, 4)}")
    if (sequence is CharBuffer) println("${sequence[0]} ${sequence.position()}")

    println("${sequence.indexOf('b')} ${sequence.indexOf('a')} ${sequence.indexOf("cd")} ${'e' in sequence}")
    println("${sequence.substring(1, 3)} ${sequence.subSequence(1, 3)} $sequence ${sequence.drop(1)} ${sequence.takeLast(2)}")
    println("${sequence.toList()} ${sequence.map { it }.joinToString("")} ${buildString { for (c in sequence) append(c) }}")
    println("${sequence.reversed()} ${sequence.startsWith("bc")} ${sequence.endsWith("de")}")
    println("${sequence.contentEquals("bcde")} ${"bcde".contentEquals(sequence)} ${sequence.toString() == "bcde"}")
    println("${StringBuilder().append(sequence)} ${"x" + sequence}")

    val sub = sequence.subSequence(1, 3)
    println("${sub[0]} ${sub[1]} ${sub.length}")

    println("${buffer.get()} ${buffer.position()} ${sequence[0]} ${sequence.length} ${buffer[1]}")

    val positioned = view()
    positioned.limit(3)
    probeViews("positioned", positioned)
    probeViews("readOnly", positioned.asReadOnlyBuffer())
    probeViews("sliced", view().slice())
    val covariant: CharBuffer = view().subSequence(1, 3)
    probeViews("sub", covariant)
}
