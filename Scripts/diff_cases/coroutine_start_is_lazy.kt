@file:OptIn(kotlinx.coroutines.InternalCoroutinesApi::class)

import kotlinx.coroutines.CoroutineStart

private fun isLazy(start: CoroutineStart): Boolean = start.isLazy

fun main() {
    println(isLazy(CoroutineStart.DEFAULT))
    println(isLazy(CoroutineStart.LAZY))
    println(isLazy(CoroutineStart.ATOMIC))
    println(isLazy(CoroutineStart.UNDISPATCHED))
}
