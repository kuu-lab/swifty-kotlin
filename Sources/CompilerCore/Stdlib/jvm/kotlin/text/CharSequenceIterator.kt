@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public operator fun CharSequence.iterator(): CharIterator = object : CharIterator() {
    private var index = 0

    override fun hasNext(): Boolean = index < length

    override fun nextChar(): Char {
        val current = index
        index++
        return get(current)
    }
}
