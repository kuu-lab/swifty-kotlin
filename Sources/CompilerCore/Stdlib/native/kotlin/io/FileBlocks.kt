package kotlin.io

import java.io.File

public fun File.forEachBlock(action: (ByteArray, Int) -> Unit): Unit =
    forEachBlock(4096, action)

public fun File.forEachBlock(blockSize: Int, action: (ByteArray, Int) -> Unit) {
    // Bound a single Native scratch allocation. Reject an oversized request
    // rather than silently changing the observable callback buffer length.
    // The ordinary Kotlin lower clamp and accepted block sizes are unchanged.
    if (blockSize > 16 * 1024 * 1024) {
        throw IllegalArgumentException("Native File.forEachBlock blockSize exceeds 16 MiB")
    }
    val buffer = ByteArray(if (blockSize < 512) 512 else blockSize)
    inputStream().use { input ->
        while (true) {
            val count = input.read(buffer, 0, buffer.size)
            if (count <= 0) break
            action(buffer, count)
        }
    }
}
