package kotlin.collections

@ExperimentalUnsignedTypes
public inline val UByteArray.indices: IntRange get() = asByteArray().indices

@ExperimentalUnsignedTypes
public inline val UShortArray.indices: IntRange get() = asShortArray().indices

@ExperimentalUnsignedTypes
public inline val UIntArray.indices: IntRange get() = asIntArray().indices

@ExperimentalUnsignedTypes
public inline val ULongArray.indices: IntRange get() = asLongArray().indices
