package kotlin.text

// JVM-compatible directionality over Native UTF-16 code units. Keep the
// enum's existing declaration order; Java isolate codes have no entry in
// Kotlin's CharDirectionality enum and must report the Kotlin exception.
public val Char.directionality: CharDirectionality
    get() {
        val directionality = unicodeDirectionalityCode(code)
        if (directionality < -1 || directionality > 18) {
            throw IllegalArgumentException("Directionality #$directionality is not defined.")
        }
        return CharDirectionality.entries[directionality + 1]
    }
