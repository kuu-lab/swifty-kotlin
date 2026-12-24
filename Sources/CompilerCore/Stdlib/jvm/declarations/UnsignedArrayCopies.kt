package kotlin.collections

@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
public inline fun UByteArray.copyOf(): UByteArray =
    java.util.Arrays.copyOf(this.asByteArray(), size)!!.asUByteArray()

@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
public inline fun UShortArray.copyOf(): UShortArray =
    java.util.Arrays.copyOf(this.asShortArray(), size)!!.asUShortArray()

@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
public inline fun UIntArray.copyOf(): UIntArray =
    java.util.Arrays.copyOf(this.asIntArray(), size)!!.asUIntArray()

@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
public inline fun ULongArray.copyOf(): ULongArray =
    java.util.Arrays.copyOf(this.asLongArray(), size)!!.asULongArray()
