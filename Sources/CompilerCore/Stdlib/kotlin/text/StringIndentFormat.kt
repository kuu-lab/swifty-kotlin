package kotlin.text

// String indent and format functions migrated from Swift Runtime.
// MIGRATION-TEXT-006

internal fun String.normalizeLineSeparators(): String {
    val sb = StringBuilder()
    var i = 0
    while (i < this.length) {
        val c = this[i]
        if (c == '\r') {
            sb.append('\n')
            if (i + 1 < this.length && this[i + 1] == '\n') {
                i++
            }
        } else {
            sb.append(c)
        }
        i++
    }
    return sb.toString()
}
internal fun String.splitIntoLines(): List<String> {
    val result = mutableListOf<String>()
    val line = StringBuilder()
    val length = this.length
    var index = 0
    while (index < length) {
        val character = this[index]
        if (character == '\r' || character == '\n') {
            result.add(line.toString())
            line.clear()
            if (character == '\r' && index + 1 < length && this[index + 1] == '\n') {
                index++
            }
        } else {
            line.append(character)
        }
        index++
    }
    result.add(line.toString())
    return result
}

private fun String.leadingWhitespaceCount(): Int {
    var count = 0
    while (count < length) {
        val c = this[count]
        if (!c.isWhitespace()) break
        count++
    }
    return count
}

private fun String.trimBlankEdges(): List<String> {
    val lines = splitIntoLines()
    var start = 0
    var end = lines.size
    if (start < end && lines[start].isBlank()) start++
    if (end > start && lines[end - 1].isBlank()) end--
    return lines.subList(start, end)
}

public fun String.trimIndent(): String {
    return replaceIndent("")
}

public fun String.replaceIndent(newIndent: String = ""): String {
    val lines = trimBlankEdges()
    if (lines.isEmpty()) return ""

    var minimumIndent = Int.MAX_VALUE
    for (line in lines) {
        if (!line.isBlank()) {
            val indent = line.leadingWhitespaceCount()
            if (indent < minimumIndent) {
                minimumIndent = indent
            }
        }
    }
    if (minimumIndent == Int.MAX_VALUE) {
        minimumIndent = 0
    }

    val sb = StringBuilder()
    var first = true
    for (line in lines) {
        if (!first) sb.append('\n')
        sb.append(newIndent)
        if (minimumIndent < line.length) {
            sb.append(line.substring(minimumIndent))
        }
        first = false
    }
    return sb.toString()
}

public fun String.trimMargin(marginPrefix: String = "|"): String {
    return replaceIndentByMargin("", marginPrefix)
}

public fun String.replaceIndentByMargin(newIndent: String = "", marginPrefix: String = "|"): String {
    if (marginPrefix.isBlank()) {
        throw IllegalArgumentException("marginPrefix must be non-blank string.")
    }
    val lines = trimBlankEdges()
    if (lines.isEmpty()) return ""

    val sb = StringBuilder()
    var first = true
    for (line in lines) {
        if (!first) sb.append('\n')
        val firstNonWhitespaceIndex = line.indexOfFirst { !it.isWhitespace() }
        if (firstNonWhitespaceIndex >= 0 && line.startsWith(marginPrefix, firstNonWhitespaceIndex)) {
            sb.append(newIndent)
            sb.append(line.substring(firstNonWhitespaceIndex + marginPrefix.length))
        } else {
            sb.append(line)
        }
        first = false
    }
    return sb.toString()
}

public fun String.prependIndent(indent: String = "    "): String {
    val lines = splitIntoLines()
    val sb = StringBuilder()
    var first = true
    for (line in lines) {
        if (!first) sb.append('\n')
        if (line.isBlank()) {
            if (line.length < indent.length) {
                sb.append(indent)
            } else {
                sb.append(line)
            }
        } else {
            sb.append(indent)
            sb.append(line)
        }
        first = false
    }
    return sb.toString()
}
