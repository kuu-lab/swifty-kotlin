package kotlin.collections

@Suppress("UNCHECKED_CAST")
public fun <T> Array<T>.sliceArray(indices: Collection<Int>): Array<T> {
    val size = indices.size
    // Allocate null storage with the original runtime component, rather than
    // copying values into the result before iterating the indices.
    val empty = java.util.Arrays.copyOf<T>(this, 0)
    val result = java.util.Arrays.copyOf<T?>(empty, size)
    var targetIndex = 0
    val sourceIndices: Iterable<Int> = indices
    val iterator = sourceIndices.iterator()
    while (iterator.hasNext()) {
        val sourceIndex = iterator.next()
        result[targetIndex++] = this[sourceIndex]
    }
    return result as Array<T>
}
