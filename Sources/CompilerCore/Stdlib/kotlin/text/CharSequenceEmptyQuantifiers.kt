@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

public fun CharSequence.any(): Boolean {
    return !isEmpty()
}

public fun CharSequence.none(): Boolean {
    return isEmpty()
}
