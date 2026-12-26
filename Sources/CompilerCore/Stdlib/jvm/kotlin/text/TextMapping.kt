@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

import java.util.ArrayList

public inline fun <R> CharSequence.map(transform: (Char) -> R): List<R> {
    val result = ArrayList<R>(this.length)
    for (c in this) result.add(transform(c))
    return result
}

public inline fun <R> CharSequence.mapIndexed(transform: (Int, Char) -> R): List<R> {
    val result = ArrayList<R>(this.length)
    var index = 0
    for (c in this) result.add(transform(index++, c))
    return result
}

public inline fun <R : Any> CharSequence.mapNotNull(transform: (Char) -> R?): List<R> {
    val result = ArrayList<R>()
    for (c in this) {
        val item = transform(c)
        if (item != null) result.add(item)
    }
    return result
}

public inline fun <R : Any> CharSequence.mapIndexedNotNull(transform: (Int, Char) -> R?): List<R> {
    val result = ArrayList<R>()
    var index = 0
    for (c in this) {
        val item = transform(index++, c)
        if (item != null) result.add(item)
    }
    return result
}

public inline fun <R> CharSequence.flatMap(transform: (Char) -> Iterable<R>): List<R> {
    val result = ArrayList<R>()
    for (c in this) {
        val items = transform(c)
        if (items is Collection<R>) {
            result.addAll(items)
        } else {
            for (item in items) result.add(item)
        }
    }
    return result
}

@IgnorableReturnValue
public inline fun <R, C : MutableCollection<in R>> CharSequence.mapTo(destination: C, transform: (Char) -> R): C {
    for (element in this) destination.add(transform(element))
    return destination
}

@IgnorableReturnValue
public inline fun <R, C : MutableCollection<in R>> CharSequence.mapIndexedTo(destination: C, transform: (index: Int, Char) -> R): C {
    var index = 0
    for (element in this) destination.add(transform(index++, element))
    return destination
}

@IgnorableReturnValue
public inline fun <R : Any, C : MutableCollection<in R>> CharSequence.mapNotNullTo(destination: C, transform: (Char) -> R?): C {
    forEach { element ->
        val value = transform(element)
        if (value != null) destination.add(value)
    }
    return destination
}

@IgnorableReturnValue
public inline fun <R : Any, C : MutableCollection<in R>> CharSequence.mapIndexedNotNullTo(destination: C, transform: (index: Int, Char) -> R?): C {
    forEachIndexed { index, element ->
        val value = transform(index, element)
        if (value != null) destination.add(value)
    }
    return destination
}
