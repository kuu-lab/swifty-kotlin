package kotlin.collections

import kotlin.jvm.JvmWildcard

public inline fun <K, V, R, C : MutableCollection<in R>> Map<out K, V>.mapTo(
    destination: C,
    transform: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> R
): C {
    for (entry in this.entries) {
        destination.add(transform(entry))
    }
    return destination
}

public inline fun <K, V, R : Any, C : MutableCollection<in R>> Map<out K, V>.mapNotNullTo(
    destination: C,
    transform: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> R?
): C {
    for (entry in this.entries) {
        val value = transform(entry)
        if (value != null) destination.add(value)
    }
    return destination
}
