@file:kotlin.jvm.JvmName("UCollectionsKt")
package kotlin.collections

@kotlin.jvm.JvmName("sumOfUByte")
public fun Iterable<UByte>.sum(): UInt {
    var sum = 0u
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfUShort")
public fun Iterable<UShort>.sum(): UInt {
    var sum = 0u
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfUInt")
public fun Iterable<UInt>.sum(): UInt {
    var sum = 0u
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfULong")
public fun Iterable<ULong>.sum(): ULong {
    var sum = 0uL
    for (element in this) sum += element
    return sum
}
