package kotlin.ranges
class IntRange: IntProgression, ClosedRange<Int>, OpenEndRange<Int> {
    override fun iterator(): kotlin.collections.IntIterator = null!!
    constructor(start: Int, endInclusive: Int): super(start, endInclusive, 1)
    override val start: Int get() = 0
    override val endInclusive: Int get() = 0
    override val endExclusive: Int get() = 0
    override fun isEmpty(): Boolean = false
    override operator fun contains(value: Int): Boolean = false
    override fun toString(): String = null!!
    companion object {
        val EMPTY: IntRange get() = null!!
    }
}
