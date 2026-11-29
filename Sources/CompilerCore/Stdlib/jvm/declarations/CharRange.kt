package kotlin.ranges

open class CharProgression: Iterable<Char> {
    constructor(first: Char, last: Char, step: Int)
    val first: Char get() = 'a'
    val last: Char get() = 'a'
    val step: Int get() = 0
    open fun isEmpty(): Boolean = false
    override fun iterator(): kotlin.collections.Iterator<Char> = null!!
    companion object {
        fun fromClosedRange(rangeStart: Char, rangeEnd: Char, step: Int): CharProgression = null!!
    }
}

class CharRange: CharProgression, ClosedRange<Char>, OpenEndRange<Char> {
    override fun iterator(): kotlin.collections.Iterator<Char> = null!!
    constructor(start: Char, endInclusive: Char): super(start, endInclusive, 1)
    override val start: Char get() = first
    override val endInclusive: Char get() = last
    val endExclusive: Char get() = last
    override fun isEmpty(): Boolean = false
    override operator fun contains(value: Char): Boolean = false
    override fun toString(): String = null!!
}
