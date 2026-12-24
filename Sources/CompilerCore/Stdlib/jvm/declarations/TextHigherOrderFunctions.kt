package kotlin.text
inline fun <K, V, M : MutableMap<in K, in V>> CharSequence.associateTo(
    destination: M,
    transform: (Char) -> Pair<K, V>
): M {
    for (item in this) {
        val pair = transform(item)
        destination[pair.first] = pair.second
    }
    return destination
}
inline fun CharSequence.sumBy(selector: (Char) -> Int): Int { var sum = 0; for (c in this) sum += selector(c); return sum }
inline fun CharSequence.sumByDouble(selector: (Char) -> Double): Double { var sum = 0.0; for (c in this) sum += selector(c); return sum }
inline fun CharSequence.toSet(): Set<Char> { val result = mutableSetOf<Char>(); for (c in this) result.add(c); return result }
