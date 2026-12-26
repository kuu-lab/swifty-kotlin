package kotlin.jvm.internal

public fun <T> iterator(array: Array<out T>): Iterator<T> = object : Iterator<T> {
    private var index = 0

    override fun hasNext(): Boolean = index < array.size

    override fun next(): T {
        try {
            return array[index++]
        } catch (exception: ArrayIndexOutOfBoundsException) {
            index--
            throw NoSuchElementException(exception.message)
        }
    }
}
