package kotlin.text

// The Unicode bridge returns the ordinal, not an enum handle. Use the
// declared enum entries so the ordinary property returns the actual value.
public val Char.category: CharCategory
    get() = CharCategory.entries[__charUnicodeCategory(this.code)]
