/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/Char.kt>.
 */
package kotlin

import kotlin.internal.KsSymbolName
import kotlin.text.__charFromCode

@KsSymbolName("kk_char_code")
private external fun __charCodeUnit(value: Char): Int

public val Char.code: Int
    get() = __charCodeUnit(this)

public inline fun Char(code: Int): Char {
    if (code < 0 || code > 0xFFFF) {
        throw IllegalArgumentException("Invalid Char code: $code")
    }
    return __charFromCode(code)
}

public inline fun Char(code: UShort): Char = __charFromCode(code.toInt())

// KSP-771: KSwift's vararg parameter representation is not itself a CharArray,
// so copy the elements into the primitive array returned by the Kotlin API.
public inline fun charArrayOf(vararg elements: Char): CharArray {
    val result = CharArray(elements.size)
    var index = 0
    while (index < elements.size) {
        result[index] = elements[index]
        index++
    }
    return result
}
