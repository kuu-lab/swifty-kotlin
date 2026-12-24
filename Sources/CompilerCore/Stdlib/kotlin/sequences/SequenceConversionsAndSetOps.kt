package kotlin.sequences

import kotlin.internal.KsSymbolName
import kotlin.random.Random

public inline fun <T> Sequence<T>.forEach(action: (T) -> Unit): Unit {
    for (element in this) action(element)
}

public inline fun <T> Sequence<T>.forEachIndexed(action: (index: Int, T) -> Unit): Unit {
    var index = 0
    for (item in this) action(checkIndexOverflow(index++), item)
}

public inline fun <T> Sequence<T>.find(predicate: (T) -> Boolean): T? {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (predicate(element)) return element
    }
    return null
}

public inline fun <T> Sequence<T>.findLast(predicate: (T) -> Boolean): T? {
    var last: T? = null
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (predicate(element)) last = element
    }
    return last
}

public fun <T> Sequence<T>.first(): T {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException("Sequence is empty.")
    return iterator.next()
}

public inline fun <T> Sequence<T>.first(predicate: (T) -> Boolean): T {
    for (element in this) {
        if (predicate(element)) return element
    }
    throw NoSuchElementException("Sequence contains no element matching the predicate.")
}

public fun <T> Sequence<T>.firstOrNull(): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    return iterator.next()
}

public inline fun <T> Sequence<T>.firstOrNull(predicate: (T) -> Boolean): T? {
    for (element in this) {
        if (predicate(element)) return element
    }
    return null
}

@SinceKotlin("1.5")
@kotlin.internal.InlineOnly
public inline fun <T, R : Any> Sequence<T>.firstNotNullOfOrNull(transform: (T) -> R?): R? {
    for (element in this) {
        val result = transform(element)
        if (result != null) return result
    }
    return null
}

@SinceKotlin("1.5")
@kotlin.internal.InlineOnly
public inline fun <T, R : Any> Sequence<T>.firstNotNullOf(transform: (T) -> R?): R {
    for (element in this) {
        val result = transform(element)
        if (result != null) return result
    }
    throw NoSuchElementException("No element of the sequence was transformed to a non-null value.")
}

public inline fun <T, R> Sequence<T>.fold(initial: R, operation: (acc: R, T) -> R): R {
    var accumulator = initial
    for (element in this) accumulator = operation(accumulator, element)
    return accumulator
}

public inline fun <T, R> Sequence<T>.foldIndexed(initial: R, operation: (index: Int, acc: R, T) -> R): R {
    var index = 0
    var accumulator = initial
    for (element in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        accumulator = operation(index, accumulator, element)
        index += 1
    }
    return accumulator
}

// KSP-1357: single()/singleOrNull() stop after the second element instead of
// materializing the sequence.
public fun <T> Sequence<T>.single(): T {
    val iterator = this.iterator()
    if (!iterator.hasNext()) throw NoSuchElementException("Sequence is empty.")
    val single = iterator.next()
    if (iterator.hasNext()) throw IllegalArgumentException("Sequence has more than one element.")
    return single
}

public inline fun <T> Sequence<T>.single(predicate: (T) -> Boolean): T {
    var single: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            if (found) throw IllegalArgumentException("Sequence contains more than one matching element.")
            single = element
            found = true
        }
    }
    if (!found) throw NoSuchElementException("Sequence contains no element matching the predicate.")
    @Suppress("UNCHECKED_CAST")
    return single as T
}

public fun <T> Sequence<T>.singleOrNull(): T? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    val single = iterator.next()
    if (iterator.hasNext()) return null
    return single
}

public inline fun <T> Sequence<T>.singleOrNull(predicate: (T) -> Boolean): T? {
    var single: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            if (found) return null
            single = element
            found = true
        }
    }
    if (!found) return null
    return single
}

// KSP-1351: elements are consumed lazily through the iterator and predicate
// overloads evaluate in encounter order.
public fun <T> Sequence<T>.last(): T {
    val iterator = this.iterator()
    if (!iterator.hasNext()) throw NoSuchElementException("Sequence is empty.")
    var last = iterator.next()
    while (iterator.hasNext()) last = iterator.next()
    return last
}

public inline fun <T> Sequence<T>.last(predicate: (T) -> Boolean): T {
    var last: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            last = element
            found = true
        }
    }
    if (!found) throw NoSuchElementException("Sequence contains no element matching the predicate.")
    @Suppress("UNCHECKED_CAST")
    return last as T
}

public fun <T> Sequence<T>.lastOrNull(): T? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var last = iterator.next()
    while (iterator.hasNext()) last = iterator.next()
    return last
}

public inline fun <T> Sequence<T>.lastOrNull(predicate: (T) -> Boolean): T? {
    var last: T? = null
    for (element in this) {
        if (predicate(element)) {
            last = element
        }
    }
    return last
}

public fun <@kotlin.internal.OnlyInputTypes T> Sequence<T>.indexOf(element: T): Int {
    val iterator = this.iterator()
    var i = 0
    while (iterator.hasNext()) {
        val item = iterator.next()
        checkIndexOverflow(i)
        if (element == item) return i
        i += 1
    }
    return -1
}


// KSP-1341: elementAt* reads at most index + 1 elements instead of
// materializing the sequence.
public fun <T> Sequence<T>.elementAt(index: Int): T {
    return elementAtOrElse(index) { throw IndexOutOfBoundsException("Sequence doesn't contain element at index $index.") }
}

public fun <T> Sequence<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T {
    if (index < 0) return defaultValue(index)
    val iterator = iterator()
    var count = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (index == count++) return element
    }
    return defaultValue(index)
}

public fun <T> Sequence<T>.elementAtOrNull(index: Int): T? {
    if (index < 0) return null
    val iterator = iterator()
    var count = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (index == count++) return element
    }
    return null
}

public fun <@kotlin.internal.OnlyInputTypes T> Sequence<T>.lastIndexOf(element: T): Int {
    val iterator = this.iterator()
    var lastIndex = -1
    var index = 0
    while (iterator.hasNext()) {
        val item = iterator.next()
        checkIndexOverflow(index)
        if (element == item) lastIndex = index
        index += 1
    }
    return lastIndex
}


// KSP-1355: The accumulator may widen to a supertype of the element type
// (`<S, T : S>`), matching the Iterable declarations.
public inline fun <S, T : S> Sequence<T>.reduce(operation: (acc: S, T) -> S): S {
    val iterator = this.iterator()
    if (!iterator.hasNext()) throw UnsupportedOperationException("Empty sequence can't be reduced.")
    var accumulator: S = iterator.next()
    while (iterator.hasNext()) {
        accumulator = operation(accumulator, iterator.next())
    }
    return accumulator
}

public inline fun <S, T : S> Sequence<T>.reduceIndexed(operation: (index: Int, acc: S, T) -> S): S {
    val iterator = this.iterator()
    if (!iterator.hasNext()) throw UnsupportedOperationException("Empty sequence can't be reduced.")
    var index = 1
    var accumulator: S = iterator.next()
    while (iterator.hasNext()) {
        accumulator = operation(index, accumulator, iterator.next())
        index += 1
    }
    return accumulator
}

public inline fun <S, T : S> Sequence<T>.reduceOrNull(operation: (acc: S, T) -> S): S? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var accumulator: S = iterator.next()
    while (iterator.hasNext()) {
        accumulator = operation(accumulator, iterator.next())
    }
    return accumulator
}

public inline fun <S, T : S> Sequence<T>.reduceIndexedOrNull(operation: (index: Int, acc: S, T) -> S): S? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var index = 1
    var accumulator: S = iterator.next()
    while (iterator.hasNext()) {
        accumulator = operation(index, accumulator, iterator.next())
        index += 1
    }
    return accumulator
}

@KsSymbolName("kk_sequence_to_list")
public fun <T> Sequence<T>.toList(): List<T> {
    val result = mutableListOf<T>()
    for (element in this) result.add(element)
    return result
}

public fun <T> Sequence<T>.toMutableList(): MutableList<T> {
    val result = mutableListOf<T>()
    for (element in this) result.add(element)
    return result
}

@KsSymbolName("kk_sequence_toCollection")
public fun <T, C : MutableCollection<in T>> Sequence<T>.toCollection(destination: C): C {
    for (element in this) destination.add(element)
    return destination
}

public fun <T> Sequence<T>.toSet(): Set<T> {
    val result = mutableSetOf<T>()
    for (element in this) result.add(element)
    return result
}

@KsSymbolName("kk_sequence_toMutableSet")
public fun <T> Sequence<T>.toMutableSet(): MutableSet<T> {
    val result = mutableSetOf<T>()
    for (element in this) result.add(element)
    return result
}

@KsSymbolName("kk_sequence_toHashSet")
public fun <T> Sequence<T>.toHashSet(): MutableSet<T> = toMutableSet()

// KUU-1361: `kk_sequence_toSortedSet` now produces a sorted runtime box
// carrying the java.util.TreeSet identity, so the declared return type can
// match JVM (`SortedSet`).
@KsSymbolName("kk_sequence_toSortedSet")
public fun <T : Comparable<T>> Sequence<T>.toSortedSet(): java.util.SortedSet<T> =
    java.util.TreeSet(toMutableList())

public fun <T> Sequence<T>.toSortedSet(comparator: Comparator<in T>): java.util.SortedSet<T> {
    val result = java.util.TreeSet<T>(comparator)
    for (element in this) result.add(element)
    return result
}

public operator fun <T> Sequence<T>.plus(element: T): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var emittedElement = false

            override fun hasNext(): Boolean = sourceIterator.hasNext() || !emittedElement

            override fun next(): T {
                if (sourceIterator.hasNext()) return sourceIterator.next()
                if (!emittedElement) {
                    emittedElement = true
                    return element
                }
                throw NoSuchElementException()
            }
        }
    }
}

public fun <T> Sequence<T>.plusElement(element: T): Sequence<T> = plus(element)

public operator fun <T> Sequence<T>.plus(other: Iterable<T>): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var otherIterator: Iterator<T>? = null

            fun ensureOtherIterator() {
                if (otherIterator == null) otherIterator = other.iterator()
            }

            override fun hasNext(): Boolean {
                if (sourceIterator.hasNext()) return true
                ensureOtherIterator()
                return otherIterator!!.hasNext()
            }

            override fun next(): T {
                if (sourceIterator.hasNext()) return sourceIterator.next()
                ensureOtherIterator()
                if (!otherIterator!!.hasNext()) throw NoSuchElementException()
                return otherIterator!!.next()
            }
        }
    }
}

public operator fun <T> Sequence<T>.plus(other: Sequence<T>): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var otherIterator: Iterator<T>? = null

            fun ensureOtherIterator() {
                if (otherIterator == null) otherIterator = other.iterator()
            }

            override fun hasNext(): Boolean {
                if (sourceIterator.hasNext()) return true
                ensureOtherIterator()
                return otherIterator!!.hasNext()
            }

            override fun next(): T {
                if (sourceIterator.hasNext()) return sourceIterator.next()
                ensureOtherIterator()
                if (!otherIterator!!.hasNext()) throw NoSuchElementException()
                return otherIterator!!.next()
            }
        }
    }
}

public operator fun <T> Sequence<T>.plus(other: Array<out T>): Sequence<T> {
    val source = this
    val array = other
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var index = 0

            override fun hasNext(): Boolean = sourceIterator.hasNext() || index < array.size

            override fun next(): T {
                if (sourceIterator.hasNext()) return sourceIterator.next()
                if (index < array.size) {
                    val result = array[index]
                    index = index + 1
                    return result
                }
                throw NoSuchElementException()
            }
        }
    }
}

private fun <T> Sequence<T>.minusRemoving(toRemove: List<T>): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var nextState = -2
            var nextItem: T? = null

            fun compute() {
                if (nextState == 0 || nextState == -1) return
                while (sourceIterator.hasNext()) {
                    val item = sourceIterator.next()
                    if (toRemove.none { it == item }) {
                        nextItem = item
                        nextState = 0
                        return
                    }
                }
                nextState = -1
            }

            override fun hasNext(): Boolean {
                compute()
                return nextState == 0
            }

            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                nextState = -2
                @Suppress("UNCHECKED_CAST")
                val result = nextItem as T
                nextItem = null
                return result
            }
        }
    }
}

public operator fun <T> Sequence<T>.minus(element: T): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var removed = false
            var nextState = -2
            var nextItem: T? = null

            fun compute() {
                if (nextState == 0 || nextState == -1) return
                while (sourceIterator.hasNext()) {
                    val item = sourceIterator.next()
                    if (!removed && item == element) {
                        removed = true
                    } else {
                        nextItem = item
                        nextState = 0
                        return
                    }
                }
                nextState = -1
            }

            override fun hasNext(): Boolean {
                compute()
                return nextState == 0
            }

            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                nextState = -2
                @Suppress("UNCHECKED_CAST")
                val result = nextItem as T
                nextItem = null
                return result
            }
        }
    }
}

private fun <T> buildRemovalElements(other: Iterable<T>): MutableList<T> {
    val elements = mutableListOf<T>()
    for (e in other) {
        elements.add(e)
    }
    return elements
}

private fun <T> buildRemovalElements(other: Sequence<T>): MutableList<T> {
    val elements = mutableListOf<T>()
    for (e in other) {
        elements.add(e)
    }
    return elements
}

public operator fun <T> Sequence<T>.minus(elements: Iterable<T>): Sequence<T> =
    minusRemoving(buildRemovalElements(elements))

public operator fun <T> Sequence<T>.minus(elements: Sequence<T>): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            val removalElements = buildRemovalElements(elements)
            if (removalElements.isEmpty()) return source.iterator()
            return source.minusRemoving(removalElements).iterator()
        }
    }
}

public operator fun <T> Sequence<T>.minus(elements: Array<out T>): Sequence<T> {
    if (elements.isEmpty()) return this
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = source.filterNot { item ->
            // Read the live array at each predicate call. Kotlin's Array.indexOf
            // compares the lookup value to the stored element, in that order.
            var index = 0
            var found = false
            while (index < elements.size && !found) {
                found = item == elements[index]
                index++
            }
            found
        }.iterator()
    }
}

public fun <T> Sequence<T>.minusElement(element: T): Sequence<T> = minus(element)

public fun <T> Sequence<T>.minus(predicate: (T) -> Boolean): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var nextState = -2
            var nextItem: T? = null

            fun compute() {
                if (nextState == 0 || nextState == -1) return
                while (sourceIterator.hasNext()) {
                    val item = sourceIterator.next()
                    if (!predicate(item)) {
                        nextItem = item
                        nextState = 0
                        return
                    }
                }
                nextState = -1
            }

            override fun hasNext(): Boolean {
                compute()
                return nextState == 0
            }

            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                nextState = -2
                @Suppress("UNCHECKED_CAST")
                val result = nextItem as T
                nextItem = null
                return result
            }
        }
    }
}

public fun <T> Sequence<T>.ifEmpty(defaultValue: () -> Sequence<T>): Sequence<T> = sequence {
    val iterator = this@ifEmpty.iterator()
    if (iterator.hasNext()) {
        yieldAll(iterator)
    } else {
        yieldAll(defaultValue())
    }
}

// These checks use the iterator directly: materializing the sequence reads
// past the first decisive element, including for the zero-argument checks.
public fun <T> Sequence<T>.any(): Boolean = this.iterator().hasNext()

public fun <T> Sequence<T>.any(predicate: (T) -> Boolean): Boolean {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        if (predicate(iterator.next())) return true
    }
    return false
}

public fun <T> Sequence<T>.all(predicate: (T) -> Boolean): Boolean {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        if (!predicate(iterator.next())) return false
    }
    return true
}

public fun <T> Sequence<T>.none(): Boolean = !this.iterator().hasNext()

public fun <T> Sequence<T>.none(predicate: (T) -> Boolean): Boolean {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        if (predicate(iterator.next())) return false
    }
    return true
}

@KsSymbolName("kk_sequence_constrainOnce")
public fun <T> Sequence<T>.constrainOnce(): Sequence<T> {
    val source = this
    var used = false
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            if (used) throw IllegalStateException("Sequence can be consumed only once.")
            used = true
            return source.iterator()
        }
    }
}

// A stateful but lazy sequence: buffer on the first traversal, then choose
// one element at a time. Each iterator owns a new buffer, and the supplied
// random instance is shared just as in Kotlin's ordinary Sequence API.
public fun <T> Sequence<T>.shuffled(): Sequence<T> = shuffled(Random.Default)

public fun <T> Sequence<T>.shuffled(random: Random): Sequence<T> = sequence {
    val buffer = this@shuffled.toMutableList()
    while (buffer.isNotEmpty()) {
        val index = if (random === Random.Default) Random.Default.nextInt(buffer.size) else random.nextInt(buffer.size)
        val last = buffer.removeAt(buffer.size - 1)
        if (index < buffer.size) {
            val selected = buffer[index]
            buffer[index] = last
            yield(selected)
        } else {
            yield(last)
        }
    }
}

public fun <T> Sequence<T>?.orEmpty(): Sequence<T> = this ?: emptySequence()

public inline fun <T, K> Sequence<T>.groupingBy(crossinline keySelector: (T) -> K): Grouping<T, K> {
    val source = this
    return object : Grouping<T, K> {
        override fun sourceIterator(): Iterator<T> = source.iterator()
        override fun keyOf(element: T): K = keySelector(element)
    }
}

// KSP-1359: The sibling Int and Double sumOf overloads already live in
// SequenceAggregateHOF.kt (kotlin.collections), and Sequence<Int>.sum() lives
// there too.
public fun Sequence<Byte>.sum(): Int {
    var sum = 0
    for (element in this) sum += element
    return sum
}

public fun Sequence<Short>.sum(): Int {
    var sum = 0
    for (element in this) sum += element
    return sum
}

public fun Sequence<Double>.sum(): Double {
    var sum = 0.0
    for (element in this) sum += element
    return sum
}

public fun Sequence<Float>.sum(): Float {
    var sum = 0.0f
    for (element in this) sum += element
    return sum
}

public fun Sequence<Long>.sum(): Long {
    var sum = 0L
    for (element in this) sum += element
    return sum
}

@SinceKotlin("1.5")
public fun Sequence<UByte>.sum(): UInt {
    var sum = 0u
    for (element in this) sum += element
    return sum
}

@SinceKotlin("1.5")
public fun Sequence<UInt>.sum(): UInt {
    var sum = 0u
    for (element in this) sum += element
    return sum
}

@SinceKotlin("1.5")
public fun Sequence<ULong>.sum(): ULong {
    var sum = 0uL
    for (element in this) sum += element
    return sum
}

@SinceKotlin("1.5")
public fun Sequence<UShort>.sum(): UInt {
    var sum = 0u
    for (element in this) sum += element
    return sum
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.sumOf(selector: (T) -> Long): Long {
    var sum = 0L
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.5")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.sumOf(selector: (T) -> UInt): UInt {
    var sum = 0u
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.5")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.sumOf(selector: (T) -> ULong): ULong {
    var sum = 0uL
    for (element in this) sum += selector(element)
    return sum
}

// KUU-1413: These averages mirror the Iterable counterparts in Iterables.kt —
// Double accumulation and NaN for empty input — while iterating lazily instead
// of materializing. Sequence<Int>.average() lives in SequenceAggregateHOF.kt
// (kotlin.collections) alongside the Int sum decl.
private fun checkSequenceAverageCountOverflow(count: Int): Int {
    if (count < 0) throw ArithmeticException("Count overflow has happened.")
    return count
}

public fun Sequence<Byte>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

public fun Sequence<Short>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

public fun Sequence<Long>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

public fun Sequence<Float>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

public fun Sequence<Double>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}
