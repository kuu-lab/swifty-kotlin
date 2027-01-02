package java.util

import kotlin.collections.LinkedHashSet
import kotlin.internal.KsPlatformType

public class Properties : Hashtable<Any, Any>() {
    private var defaults: Properties? = null

    public constructor() : super()

    public constructor(defaults: Properties?) : super() {
        this.defaults = defaults
    }

    public fun getProperty(key: String): @KsPlatformType String {
        val value = get(key)
        if (value is String) return value
        return defaults?.getProperty(key)
    }

    public fun getProperty(key: String, defaultValue: String): @KsPlatformType String =
        getProperty(key) ?: defaultValue

    public fun setProperty(key: String, value: String): @KsPlatformType Any = put(key, value)

    public fun propertyNames(): Enumeration<Any> {
        val names = LinkedHashSet<Any>()
        collectPropertyNames(names)
        return IteratorBackedEnumeration<Any>(names.iterator())
    }

    private fun collectPropertyNames(names: MutableSet<Any>) {
        val inherited = defaults
        if (inherited != null) inherited.collectPropertyNames(names)
        for (key in keys) names.add(key as String)
    }

    public fun stringPropertyNames(): kotlin.collections.Set<String> =
        Collections.unmodifiableSet(collectStringPropertyNames())

    private fun collectStringPropertyNames(): kotlin.collections.Set<String> {
        val names = LinkedHashSet<String>()
        for (entry in entries) {
            val key = entry.key
            val value = entry.value
            if (key is String && value is String) names.add(key)
        }
        val inherited = defaults
        if (inherited != null) names.addAll(inherited.collectStringPropertyNames())
        return names
    }
}
