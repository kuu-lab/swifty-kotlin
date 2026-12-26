package kotlin

import kotlin.internal.KsSymbolName

// KSwiftK compatibility exception for checked array and buffer allocation.
// Preserve the runtime's typed exception storage and existing constructors.
public open class NegativeArraySizeException : RuntimeException {
    @KsSymbolName("kk_negative_array_size_exception_new")
    public constructor()

    @KsSymbolName("kk_negative_array_size_exception_new_message")
    public constructor(message: String?)
}
