package kotlin

public data class Pair<out A, out B>(public val first: A, public val second: B) : java.io.Serializable {
    override fun toString(): String = "($first, $second)"
}

public data class Triple<out A, out B, out C>(
    public val first: A,
    public val second: B,
    public val third: C
) : java.io.Serializable {
    @Deprecated("Retained for binary compatibility with earlier Triple callers", level = DeprecationLevel.HIDDEN)
    public fun toList(): List<Any?> = listOf(first, second, third)

    override fun toString(): String = "($first, $second, $third)"
}

public infix fun <A, B> A.to(that: B): Pair<A, B> = Pair(this, that)

public fun <T> Pair<T, T>.toList(): List<T> = listOf(this.first, this.second)

public fun <T> Triple<T, T, T>.toList(): List<T> = listOf(this.first, this.second, this.third)
