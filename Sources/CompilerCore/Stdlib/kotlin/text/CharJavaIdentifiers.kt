package kotlin.text

public fun Char.isJavaIdentifierStart(): Boolean =
    java.lang.Character.isJavaIdentifierStart(this.code)
