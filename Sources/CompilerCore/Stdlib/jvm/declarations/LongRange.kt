package kotlin.ranges

open class LongProgression: Iterable<Long> {
    constructor(first: Long, last: Long, step: Long)
    val first: Long get() = 0L
    val last: Long get() = 0L
    val step: Long get() = 0L
    open fun isEmpty(): Boolean = false
    override fun iterator(): kotlin.collections.LongIterator = null!!
    companion object {
        fun fromClosedRange(rangeStart: Long, rangeEnd: Long, step: Long): LongProgression = null!!
    }
}

class LongRange: LongProgression {
    override fun iterator(): kotlin.collections.LongIterator = null!!
    constructor(start: Long, endInclusive: Long): super(start, endInclusive, 1L)
    val start: Long get() = 0L
    val endInclusive: Long get() = 0L
    override fun isEmpty(): Boolean = false
    operator fun contains(value: Long): Boolean = false
    override fun toString(): String = null!!
    companion object {
        val EMPTY: LongRange get() = null!!
    }
}
