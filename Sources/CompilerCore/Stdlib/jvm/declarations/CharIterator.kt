package kotlin.collections

abstract class CharIterator: Iterator<Char> {
    fun remove(): Unit = throw UnsupportedOperationException()
    abstract override operator fun hasNext(): Boolean
    abstract fun nextChar(): Char
    final override operator fun next(): Char = null!!

    @kotlin.jvm.JvmName("next")
    fun boxedNext(): Char? = nextChar()
}
