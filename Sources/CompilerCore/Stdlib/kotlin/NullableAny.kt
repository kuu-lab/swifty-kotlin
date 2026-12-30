package kotlin

public inline fun Any?.toString(): String {
    if (this === null) return "null"
    return this.toString()
}

public inline fun Any?.hashCode(): Int {
    if (this === null) return 0
    return this.hashCode()
}
