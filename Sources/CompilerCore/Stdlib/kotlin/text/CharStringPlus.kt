package kotlin.text

public inline operator fun Char.plus(other: String): String = this.toString() + other
