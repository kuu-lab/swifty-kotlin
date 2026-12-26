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

@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
public inline fun UByteArray.copyOf(newSize: Int): UByteArray =
    java.util.Arrays.copyOf(this.asByteArray(), newSize)!!.asUByteArray()

@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
public inline fun UShortArray.copyOf(newSize: Int): UShortArray =
    java.util.Arrays.copyOf(this.asShortArray(), newSize)!!.asUShortArray()

@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
public inline fun UIntArray.copyOf(newSize: Int): UIntArray =
    java.util.Arrays.copyOf(this.asIntArray(), newSize)!!.asUIntArray()

@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
public inline fun ULongArray.copyOf(newSize: Int): ULongArray =
    java.util.Arrays.copyOf(this.asLongArray(), newSize)!!.asULongArray()
