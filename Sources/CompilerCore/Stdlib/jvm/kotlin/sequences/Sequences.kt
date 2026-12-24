package kotlin.sequences

import kotlin.contracts.InvocationKind
import kotlin.contracts.contract
private object EmptySequence: Sequence<Any?> {
    override fun iterator(): Iterator<Any?> = object: Iterator<Any?> {
        override fun hasNext(): Boolean = false
        override fun next(): Any? = throw NoSuchElementException()
    }
}
public fun <T> emptySequence(): Sequence<T> = EmptySequence as Sequence<T>
public fun <T> sequenceOf(element: T): Sequence<T> = listOf(element).asSequence()
public fun <T> sequenceOf(vararg elements: T): Sequence<T> = object: Sequence<T> {
    override fun iterator(): Iterator<T> = object: Iterator<T> {
        var index = 0
        override fun hasNext(): Boolean = index < elements.size
        override fun next(): T {
            if (!hasNext()) throw NoSuchElementException()
            val element = elements[index]
            index++
            return element
        }
    }
}

private class GeneratorSequence<T: Any>(val seed: () -> T?, val advance: (T) -> T?): Sequence<T> {
    override fun iterator(): Iterator<T> = object: Iterator<T> {
        var state = -2
        var item: T? = null
        fun calculateNext() {
            item = if (state == -2) seed() else advance(item!!)
            state = if (item == null) 0 else 1
        }
        override fun hasNext(): Boolean {
            if (state < 0) calculateNext()
            return state == 1
        }
        override fun next(): T {
            if (state < 0) calculateNext()
            if (state == 0) throw NoSuchElementException()
            val result = item!!
            state = -1
            return result
        }
    }
}
@kotlin.internal.LowPriorityInOverloadResolution
public fun <T: Any> generateSequence(seed: T?, nextFunction: (T) -> T?): Sequence<T> = GeneratorSequence({ seed }, nextFunction)
public fun <T: Any> generateSequence(seedFunction: () -> T?, nextFunction: (T) -> T?): Sequence<T> = GeneratorSequence(seedFunction, nextFunction)
public fun <T: Any> generateSequence(nextFunction: () -> T?): Sequence<T> = GeneratorSequence(nextFunction, { nextFunction() }).constrainOnce()

public fun <T> Sequence<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    if (index < 0) return defaultValue(index)
    val iterator = iterator()
    var count = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (index == count++) return element
    }
    return defaultValue(index)
}
public fun <@kotlin.internal.OnlyInputTypes T> Sequence<T>.indexOf(element: T): Int {
    var index = 0
    for (item in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        if (element == item) return index
        index++
    }
    return -1
}

public fun <@kotlin.internal.OnlyInputTypes T> Sequence<T>.lastIndexOf(element: T): Int {
    var lastIndex = -1
    var index = 0
    for (item in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        if (element == item) lastIndex = index
        index++
    }
    return lastIndex
}
