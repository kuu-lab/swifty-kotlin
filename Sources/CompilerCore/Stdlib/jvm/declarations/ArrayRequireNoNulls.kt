package kotlin.collections

fun <T : Any> Array<out T?>.requireNoNulls(): Array<T> = null!!
