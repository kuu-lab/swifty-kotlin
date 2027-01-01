@file:kotlin.jvm.JvmName("UIntKt")
package kotlin

@kotlin.internal.InlineOnly
public inline fun Byte.toUInt(): UInt = this.toInt().toUInt()

@kotlin.internal.InlineOnly
public inline fun Short.toUInt(): UInt = this.toInt().toUInt()
