package kotlin.text

// Share the Java predicate so a Char and its UTF-16 value use the same rules.
public fun Char.isJavaIdentifierPart(): Boolean =
    java.lang.Character.isJavaIdentifierPart(this.code)
