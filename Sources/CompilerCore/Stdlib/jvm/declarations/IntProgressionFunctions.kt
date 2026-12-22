package kotlin.ranges

// Inline through Iterable.contains so consumers do not link to a KSwiftK-only RangesKt method.
public inline operator fun IntProgression.contains(value: Int): Boolean = (this as Iterable<Int>).contains(value)

// `step` is an operator candidate only with the operator flag; bundled
// declarations are exempt from the legal-operator-name check the same way
// the common ProgressionConstructors.kt declaration is.
public operator infix fun IntProgression.step(step: Int): IntProgression = null!!

public infix fun LongProgression.step(step: Long): LongProgression = null!!

public fun IntProgression.reversed(): IntProgression = null!!

public inline fun IntRange.all(predicate: (Int) -> Boolean): Boolean {
    for (element in this) if (!predicate(element)) return false
    return true
}
