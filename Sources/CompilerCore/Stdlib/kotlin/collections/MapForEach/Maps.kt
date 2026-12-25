package kotlin.collections

import kotlin.jvm.JvmSuppressWildcards
import kotlin.jvm.JvmWildcard

public inline fun <K, V> Map<out K, V>.forEach(action: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> @JvmSuppressWildcards Unit) {
    for (entry in this.entries) {
        action(entry)
    }
}
