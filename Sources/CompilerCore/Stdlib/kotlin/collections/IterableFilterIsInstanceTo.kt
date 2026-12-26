package kotlin.collections
public inline fun <reified R, C : MutableCollection<in R>> Iterable<*>.filterIsInstanceTo(
    destination: C
): C {
    for (element in this) {
        if (element is R) destination.add(element)
    }
    return destination
}
