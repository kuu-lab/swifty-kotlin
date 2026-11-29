package kotlin

public open class TypeCastException: ClassCastException {
    public constructor(): super()
    public constructor(message: String?): super(message)
}
