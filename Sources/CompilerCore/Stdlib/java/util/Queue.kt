package java.util

import kotlin.internal.KsPlatformType

public interface Queue<E> : MutableCollection<E> {
    public fun offer(element: E): Boolean

    public fun poll(): @KsPlatformType E

    public fun element(): E

    public fun peek(): @KsPlatformType E

    public fun remove(): E
}
