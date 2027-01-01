package kotlin.collections

import java.util.Enumeration
import java.util.function.UnaryOperator

public fun <T> MutableList<T>.replaceAll(operator: UnaryOperator<T>) {
    replaceAll(transform = { value -> operator.apply(value) })
}

public fun <T> Enumeration<T>.toList(): List<T> {
    val result = ArrayList<T>()
    while (hasMoreElements()) {
        result.add(nextElement())
    }
    return result
}
