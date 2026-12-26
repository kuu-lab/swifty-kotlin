@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public val Collection<*>.indices: IntRange get() = 0..size - 1
public val <T> List<T>.lastIndex: Int get() = size - 1

// Keep the previously published function spellings and their JVM descriptors.
public fun Collection<*>.indices(): IntRange = this.indices
public fun <T> List<T>.indices(): IntRange = this.indices
public fun <T> List<T>.lastIndex(): Int = this.lastIndex
