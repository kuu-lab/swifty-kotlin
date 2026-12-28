import java.io.File

private fun observe(file: File, blockSize: Int) {
    var callbacks = 0
    var total = 0
    var actualSize = -1
    var reused = true
    var previous: ByteArray? = null
    file.forEachBlock(blockSize) { buffer, count ->
        if (previous != null && previous !== buffer) reused = false
        previous = buffer
        actualSize = buffer.size
        callbacks += 1
        total += count
        for (i in 0 until count) {
            if (buffer[i] != 65.toByte()) throw IllegalStateException("unexpected byte")
        }
    }
    println("$blockSize:$actualSize:$callbacks:$total:$reused")
}

fun main() {
    val file = File("data.bin")
    val empty = File("empty.bin")
    for (size in intArrayOf(-1, 0, 511, 512, 513, 4096, 16 * 1024 * 1024)) {
        observe(file, size)
    }
    observe(empty, 4096)
    var defaultSize = -1
    file.forEachBlock { buffer, _ -> defaultSize = buffer.size }
    println("default:$defaultSize")
    // This is a Native safety policy, not an upstream JVM differential case.
    // Test just above the cap to avoid attempting a giant allocation even if
    // a regression reintroduces the old implementation.
    try {
        empty.forEachBlock(16 * 1024 * 1024 + 1) { _, _ ->
            println("unexpected callback")
        }
        println("oversized:NO_EXCEPTION")
    } catch (failure: IllegalArgumentException) {
        println("oversized:IllegalArgumentException")
    }
}
