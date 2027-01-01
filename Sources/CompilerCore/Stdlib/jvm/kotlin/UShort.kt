@file:kotlin.jvm.JvmName("UShortKt")
package kotlin

@kotlin.internal.InlineOnly
public inline fun Byte.toUShort(): UShort = this.toInt().toUShort()

@kotlin.internal.InlineOnly
public inline fun Short.toUShort(): UShort = this.toInt().toUShort()
