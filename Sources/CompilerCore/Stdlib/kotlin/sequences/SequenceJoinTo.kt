package kotlin.sequences

@IgnorableReturnValue
public fun <T, A : Appendable> Sequence<T>.joinTo(
    buffer: A,
    separator: CharSequence = ", ",
    prefix: CharSequence = "",
    postfix: CharSequence = "",
    limit: Int = -1,
    truncated: CharSequence = "...",
    transform: ((T) -> CharSequence)? = null
): A {
    buffer.append(prefix)
    val iterator = this.iterator()
    var count = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        count += 1
        if (count > 1) buffer.append(separator)
        if (limit >= 0 && count > limit) break
        if (transform != null) buffer.append(transform(element))
        else if (element is CharSequence?) buffer.append(element)
        else if (element is Char) buffer.append(element)
        else buffer.append(element.toString())
    }
    if (limit >= 0 && count > limit) buffer.append(truncated)
    buffer.append(postfix)
    return buffer
}
