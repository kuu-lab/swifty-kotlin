@file:kotlin.jvm.JvmName("ByteStreamsKt")

package kotlin.io

import java.io.InputStream
import java.io.InputStreamReader
import java.io.Reader
import java.nio.charset.Charset
import kotlin.jvm.internal.__jvmInputStreamReader
import kotlin.jvm.internal.__jvmReaderRead

public fun InputStream.reader(charset: Charset = Charsets.UTF_8): InputStreamReader =
    __jvmInputStreamReader(this, charset)

public fun Reader.readText(): String {
    val buffer = CharArray(8192)
    val result = StringBuilder()
    var count = __jvmReaderRead(this, buffer)
    while (count >= 0) {
        result.append(buffer, 0, count)
        count = __jvmReaderRead(this, buffer)
    }
    return result.toString()
}
