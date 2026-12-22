package kotlin.collections

public interface Grouping<T, out K> {
    public fun sourceIterator(): Iterator<T>
    public fun keyOf(element: T): K
}
