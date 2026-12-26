@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public fun <T> Array<out T>.any(): Boolean = this.size != 0

public fun <T> Array<out T>.none(): Boolean = this.size == 0
