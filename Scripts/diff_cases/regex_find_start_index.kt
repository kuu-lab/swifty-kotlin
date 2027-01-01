private fun escapeRegexStartIndexValue(value: String?): String? =
    value?.map { if (it.code < 32 || it.code > 126) "u" + it.code.toString(16) else it.toString() }?.joinToString("")

private fun showRegexStartIndex(label: String, regex: Regex, input: String, start: Int) {
    val found = regex.find(input, start)
    val all = regex.findAll(input, start).map { "${escapeRegexStartIndexValue(it.value)}@${it.range.first}" }.toList()
    val at = regex.matchAt(input, start)?.value
    println("$label find=${escapeRegexStartIndexValue(found?.value)}@${found?.range?.first} all=$all")
    println("$label at=${escapeRegexStartIndexValue(at)} matchesAt=${regex.matchesAt(input, start)}")
}

private fun caseRegexFindStartsAtRequestedOffset() {
    showRegexStartIndex("overlap", Regex("aa"), "aaa", 1)
    showRegexStartIndex("greedy", Regex("a+"), "aaaa", 2)
    showRegexStartIndex("backReference", Regex("(a)\\1"), "aaa", 1)
    showRegexStartIndex("caret", Regex("^a"), "aaa", 1)
    showRegexStartIndex("caretMultiline", Regex("^a", RegexOption.MULTILINE), "b\na a", 2)
    showRegexStartIndex("inputStart", Regex("\\Aa"), "aaa", 1)
    showRegexStartIndex("wordBoundary", Regex("\\ba"), "aaa a", 1)
    showRegexStartIndex("lookbehind", Regex("(?<=a)b"), "ab", 1)
    showRegexStartIndex("negativeLookbehind", Regex("(?<!a)b"), "abcb", 1)
    showRegexStartIndex("previousMatch", Regex("\\Ga"), "aaab", 1)
    showRegexStartIndex("previousMatchGap", Regex("\\Ga"), "xaa", 0)
    showRegexStartIndex("dollar", Regex("a$"), "aaa", 1)
    showRegexStartIndex("empty", Regex(""), "ab", 1)
    showRegexStartIndex("atEnd", Regex("a*"), "aa", 2)
    showRegexStartIndex("highSurrogate", Regex("."), "x\uD83D\uDE00y", 1)
    showRegexStartIndex("lowSurrogate", Regex("."), "x\uD83D\uDE00y", 2)
    showRegexStartIndex("literalLowFromStart", Regex("\uDE00"), "x\uD83D\uDE00y", 0)
    showRegexStartIndex("literalLowInsidePair", Regex("\uDE00"), "x\uD83D\uDE00y", 2)
    showRegexStartIndex("literalLowThenIsolated", Regex("\uDE00"), "x\uD83D\uDE00y\uD83D\uDE00z\uDE00", 2)
    showRegexStartIndex("afterSurrogatePair", Regex("(?<=\uD83D\uDE00)y"), "x\uD83D\uDE00y", 3)
}

fun main() { caseRegexFindStartsAtRequestedOffset() }
