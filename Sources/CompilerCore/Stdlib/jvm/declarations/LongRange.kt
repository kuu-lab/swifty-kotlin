package kotlin.ranges

class LongRange: Iterable<Long>, ClosedRange<Long>, OpenEndRange<Long> {
    override fun iterator(): kotlin.collections.Iterator<Long> = null!!
    constructor(start: Long, endInclusive: Long)
    val first: Long get() = 0L
    val last: Long get() = 0L
    override val start: Long get() = 0L
    override val endInclusive: Long get() = 0L
    override val endExclusive: Long get() = 0L
    override fun isEmpty(): Boolean = false
    override operator fun contains(value: Long): Boolean = false
    override fun toString(): String = null!!
}
