package kotlin.collections.unsigned

import kotlin.collections.withIndex as withIndexInCollections

// Retain imports of the historical owned-JVM package after the facade's
// Kotlin metadata is aligned with the standard kotlin.collections API.
@ExperimentalUnsignedTypes
public fun UByteArray.withIndex(): Iterable<IndexedValue<UByte>> = this.withIndexInCollections()
@ExperimentalUnsignedTypes
public fun UShortArray.withIndex(): Iterable<IndexedValue<UShort>> = this.withIndexInCollections()
@ExperimentalUnsignedTypes
public fun UIntArray.withIndex(): Iterable<IndexedValue<UInt>> = this.withIndexInCollections()
@ExperimentalUnsignedTypes
public fun ULongArray.withIndex(): Iterable<IndexedValue<ULong>> = this.withIndexInCollections()
