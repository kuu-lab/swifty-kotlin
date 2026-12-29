package kotlin.collections

import kotlin.jvm.JvmWildcard

public inline fun <K, V, R : Any> Map<out K, V>.mapNotNull(transform: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> R?): List<R> {
    return mapNotNullTo(mutableListOf<R>(), transform)
}
