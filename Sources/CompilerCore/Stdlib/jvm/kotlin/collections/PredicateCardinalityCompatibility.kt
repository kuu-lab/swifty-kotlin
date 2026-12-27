@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

// The owned runtime previously exposed List receivers in addition to the Kotlin Iterable API.
@kotlin.jvm.JvmName("single")
internal fun <T> List<T>.legacyPredicateSingle(predicate: (T) -> Boolean): T =
    (this as Iterable<T>).single(predicate)

@kotlin.jvm.JvmName("singleOrNull")
internal fun <T> List<T>.legacyPredicateSingleOrNull(predicate: (T) -> Boolean): T? =
    (this as Iterable<T>).singleOrNull(predicate)
