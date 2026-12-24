package kotlin.collections

// JVM callers inline the stock private helper; Native retains its callable body.
public inline fun <T> Collection<T>.isNotEmpty(): Boolean = !isEmpty()
