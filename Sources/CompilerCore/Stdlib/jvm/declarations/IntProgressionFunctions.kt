package kotlin.ranges

// Inline through Iterable.contains so consumers do not link to a KSwiftK-only RangesKt method.
public inline operator fun IntProgression.contains(value: Int): Boolean = (this as Iterable<Int>).contains(value)

public infix fun IntProgression.step(step: Int): IntProgression = null!!

public infix fun LongProgression.step(step: Long): LongProgression = null!!

public fun IntProgression.reversed(): IntProgression = null!!
public fun LongProgression.reversed(): LongProgression = null!!

public inline fun IntRange.all(predicate: (Int) -> Boolean): Boolean {
    for (element in this) if (!predicate(element)) return false
    return true
}
