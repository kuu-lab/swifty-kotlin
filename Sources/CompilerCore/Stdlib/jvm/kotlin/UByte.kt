@file:kotlin.jvm.JvmName("UByteKt")
package kotlin

@kotlin.internal.InlineOnly
public inline fun Byte.toUByte(): UByte = this.toInt().toUByte()

@kotlin.internal.InlineOnly
public inline fun Short.toUByte(): UByte = this.toInt().toUByte()
