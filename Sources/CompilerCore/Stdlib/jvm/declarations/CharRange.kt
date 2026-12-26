package kotlin.ranges

open class CharProgression(first: Char, last: Char, step: Int): Iterable<Char> {
    val first: Char get() = 'a'
    val last: Char get() = 'a'
    val step: Int get() = 1
    open fun isEmpty(): Boolean = false
    override fun iterator(): kotlin.collections.CharIterator = null!!
    companion object {
        fun fromClosedRange(rangeStart: Char, rangeEnd: Char, step: Int): CharProgression = null!!
    }
}

class CharRange: CharProgression, ClosedRange<Char>, OpenEndRange<Char> {
    constructor(start: Char, endInclusive: Char): super(start, endInclusive, 1)
    override val start: Char get() = first
    override val endInclusive: Char get() = last
    override val endExclusive: Char get() = last
    override fun isEmpty(): Boolean = false
    override operator fun contains(value: Char): Boolean = false
    override fun toString(): String = null!!
    companion object {
        val EMPTY: CharRange get() = null!!
    }
}
