package kotlin.collections
abstract class CharIterator: Iterator<Char> {
    abstract override operator fun hasNext(): Boolean
    abstract fun nextChar(): Char
}
