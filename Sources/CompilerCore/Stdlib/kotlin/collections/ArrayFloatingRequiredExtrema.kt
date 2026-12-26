package kotlin.collections

@kotlin.jvm.JvmName("minOrThrow")
public fun Array<out Float>.min(): Float = minOrNull() ?: throw NoSuchElementException()

@kotlin.jvm.JvmName("maxOrThrow")
public fun Array<out Float>.max(): Float = maxOrNull() ?: throw NoSuchElementException()

@kotlin.jvm.JvmName("minOrThrow")
public fun Array<out Double>.min(): Double = minOrNull() ?: throw NoSuchElementException()

@kotlin.jvm.JvmName("maxOrThrow")
public fun Array<out Double>.max(): Double = maxOrNull() ?: throw NoSuchElementException()
