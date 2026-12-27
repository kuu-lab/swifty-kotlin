@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

inline fun <S: CharSequence> S.onEach(action: (Char) -> Unit): S {
    val chars: CharSequence = this
    for (c in chars) action(c)
    return this
}

inline fun <S: CharSequence> S.onEachIndexed(action: (Int, Char) -> Unit): S {
    val chars: CharSequence = this
    var index = 0
    for (c in chars) action(index++, c)
    return this
}
