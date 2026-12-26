package kotlinx.io

import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets

fun Source.readString(byteCount: Long): String {
    val bytes = ByteArrayOutputStream()
    var index = 0L
    while (index < byteCount) {
        bytes.write(buffer[index].toInt())
        index++
    }
    skip(byteCount)
    return bytes.toString(StandardCharsets.UTF_8.name())
}
