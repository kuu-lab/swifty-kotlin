package kotlin.sequences
@Suppress("UNCHECKED_CAST")
public inline fun <reified R> Sequence<*>.filterIsInstance(): Sequence<R> {
    return filter { it is R } as Sequence<R>
}
