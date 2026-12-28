package kotlin.collections

import kotlin.jvm.JvmSuppressWildcards
import kotlin.jvm.JvmWildcard

public fun <K, V> Map<out K, V>.any(): Boolean = !isEmpty()

public fun <K, V> Map<out K, V>.none(): Boolean = isEmpty()

public inline fun <K, V> Map<out K, V>.any(predicate: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> @JvmSuppressWildcards Boolean): Boolean {
    if (isEmpty()) return false
    for (entry in this.entries) {
        if (predicate(entry)) return true
    }
    return false
}

public inline fun <K, V> Map<out K, V>.all(predicate: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> @JvmSuppressWildcards Boolean): Boolean {
    if (isEmpty()) return true
    for (entry in this.entries) {
        if (!predicate(entry)) return false
    }
    return true
}

public inline fun <K, V> Map<out K, V>.none(predicate: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> @JvmSuppressWildcards Boolean): Boolean {
    if (isEmpty()) return true
    for (entry in this.entries) {
        if (predicate(entry)) return false
    }
    return true
}
