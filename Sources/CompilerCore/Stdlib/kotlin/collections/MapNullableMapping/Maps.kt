package kotlin.collections

import kotlin.jvm.JvmWildcard

public inline fun <K, V, R : Any> Map<out K, V>.mapNotNull(transform: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> R?): List<R> {
    val result = mutableListOf<R>()
    for (entry in this.entries) {
        val value = transform(entry)
        if (value != null) result.add(value)
    }
    return result
}
