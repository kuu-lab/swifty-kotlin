package klibcallables

class Box<T>(val item: T) {
    fun get(): T = item
}

class Marker(val prefix: String)

context(marker: Marker, offset: Long)
suspend fun Int.describe(vararg suffixes: String): String =
    marker.prefix + (this + offset) + suffixes.size
