package kotlin.ranges

open class CharProgression(first: Char, last: Char, step: Int): Iterable<Char> {
    open val first: Char get() = 'a'
    open val last: Char get() = 'a'
    val step: Int get() = 1
    open fun isEmpty(): Boolean = false
    override fun iterator(): kotlin.collections.Iterator<Char> = null!!
    companion object {
        fun fromClosedRange(rangeStart: Char, rangeEnd: Char, step: Int): CharProgression = null!!
    }
}

class CharRange: CharProgression {
    constructor(start: Char, endInclusive: Char): super(start, endInclusive, 1)
    override fun iterator(): kotlin.collections.Iterator<Char> = null!!
    val start: Char get() = 'a'
    val endInclusive: Char get() = 'a'
    override fun isEmpty(): Boolean = false
    operator fun contains(value: Char): Boolean = false
    override fun toString(): String = null!!
}
