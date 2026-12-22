package kotlin.io

import java.io.File
import java.nio.charset.Charset
import kotlinx.io.asOutputStream
import kotlinx.io.buffered
import kotlinx.io.files.Path
import kotlinx.io.files.SystemFileSystem

public fun File.appendText(text: String, charset: Charset = Charsets.UTF_8) {
    SystemFileSystem.sink(Path(path), append = true)
        .buffered().asOutputStream().bufferedWriter(charset).use { it.write(text) }
}
