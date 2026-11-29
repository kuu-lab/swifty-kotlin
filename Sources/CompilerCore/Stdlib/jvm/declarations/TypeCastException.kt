package kotlin

open class TypeCastException: ClassCastException { constructor(): super(); constructor(message: String?): super(message) }
