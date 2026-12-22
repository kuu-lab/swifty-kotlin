package kotlin.collections
inline fun <T, K, V, M : MutableMap<in K, in V>> Array<out T>.associateTo(
    destination: M,
    transform: (T) -> Pair<K, V>
): M {
    for (item in this) {
        val pair = transform(item)
        destination[pair.first] = pair.second
    }
    return destination
}
fun kotlin.UIntArray.asSequence(): kotlin.sequences.Sequence<UInt> = null!!
fun kotlin.UIntArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((UInt) -> CharSequence)? = null): String = null!!
fun kotlin.ULongArray.asSequence(): kotlin.sequences.Sequence<ULong> = null!!
fun kotlin.ULongArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((ULong) -> CharSequence)? = null): String = null!!
fun kotlin.UByteArray.asSequence(): kotlin.sequences.Sequence<UByte> = null!!
fun kotlin.UByteArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((UByte) -> CharSequence)? = null): String = null!!
fun kotlin.UShortArray.asSequence(): kotlin.sequences.Sequence<UShort> = null!!
fun kotlin.UShortArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((UShort) -> CharSequence)? = null): String = null!!
fun kotlin.UIntArray.toList(): List<UInt> = null!!
fun kotlin.UIntArray.isEmpty(): Boolean = null!!
fun kotlin.UIntArray.isNotEmpty(): Boolean = null!!
fun kotlin.ULongArray.toList(): List<ULong> = null!!
fun kotlin.ULongArray.isEmpty(): Boolean = null!!
fun kotlin.ULongArray.isNotEmpty(): Boolean = null!!
fun kotlin.UByteArray.toList(): List<UByte> = null!!
fun kotlin.UByteArray.isEmpty(): Boolean = null!!
fun kotlin.UByteArray.isNotEmpty(): Boolean = null!!
fun kotlin.UShortArray.toList(): List<UShort> = null!!
fun kotlin.UShortArray.isEmpty(): Boolean = null!!
fun kotlin.UShortArray.isNotEmpty(): Boolean = null!!
