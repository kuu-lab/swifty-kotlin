package kotlin.collections

import kotlin.jvm.JvmWildcard

@IgnorableReturnValue
public inline fun <K, V, M : MutableMap<in K, in V>> Map<out K, V>.filterTo(
    destination: M,
    predicate: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> Boolean
): M {
    for (entry in this.entries) {
        if (predicate(entry)) {
            destination.put(entry.key, entry.value)
        }
    }
    return destination
}

@IgnorableReturnValue
public inline fun <K, V, M : MutableMap<in K, in V>> Map<out K, V>.filterNotTo(
    destination: M,
    predicate: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> Boolean
): M {
    for (entry in this.entries) {
        if (!predicate(entry)) {
            destination.put(entry.key, entry.value)
        }
    }
    return destination
}
