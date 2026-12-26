@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public fun CharSequence.hasSurrogatePairAt(index: Int): Boolean {
    return index >= 0 && index <= length - 2 && this[index].isHighSurrogate() && this[index + 1].isLowSurrogate()
}
