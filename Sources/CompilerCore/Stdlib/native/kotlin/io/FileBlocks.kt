package kotlin.io

import java.io.File

public fun File.forEachBlock(action: (ByteArray, Int) -> Unit): Unit =
    forEachBlock(4096, action)

public fun File.forEachBlock(blockSize: Int, action: (ByteArray, Int) -> Unit) {
    val buffer = ByteArray(if (blockSize < 512) 512 else blockSize)
    inputStream().use { input ->
        while (true) {
            val count = input.read(buffer, 0, buffer.size)
            if (count <= 0) break
            action(buffer, count)
        }
    }
}
