package kotlin.concurrent.atomics

/**
 * KSwiftK compatibility surface preserved from the legacy compiler bootstrap.
 *
 * This enum is not a public Kotlin 2.4 stdlib API. It carries names and ordinals
 * only; no atomic operation acquires memory-order semantics from these values.
 */
public enum class MemoryOrder {
    RELAXED,
    ACQUIRE,
    RELEASE,
    ACQUIRE_RELEASE,
    SEQUENTIALLY_CONSISTENT
}
