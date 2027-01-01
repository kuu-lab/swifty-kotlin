@file:kotlin.jvm.JvmName("ULongKt")
package kotlin

@kotlin.internal.InlineOnly
public inline fun Byte.toULong(): ULong = this.toInt().toULong()

@kotlin.internal.InlineOnly
public inline fun Short.toULong(): ULong = this.toInt().toULong()
