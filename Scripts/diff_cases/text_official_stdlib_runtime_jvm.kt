// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve no explicit candidate classpath and official stdlib-only runtime (no reflect).
// DIFF_JVM_RUNTIME_PARITY: official-class-stdlib-runtime

fun apply(f: (String) -> Unit) { f("x") }

private fun casePrivateJvmTextInlineBodies() {
    val text: CharSequence = StringBuilder("ab😀a")
    val empty: CharSequence = ""
    println(text.flatMapIndexed { index, char -> if (char == 'a') listOf(index, char.code) else emptyList() })
    println(empty.flatMapIndexed { index, char -> listOf(index, char.code) })
    println(text.find { it != 'a' })
    println(text.find { it == 'z' })
    println(text.findLast { it != 'a' }?.code)
    println(empty.findLast { true })
    println(text.count())
    println(buildString { append('界'); append(text.count()) })
    println(buildString(capacity = 2) { append("ab"); append(text.find { it == 'b' }) })
    try { buildString(-1) { append('x') } } catch (_: NegativeArraySizeException) { println("negative capacity") }
}

private val noReflectTextRows = mutableListOf<String>()

private fun <T> observeNoReflectText(value: T) {
    val text = value.toString()
    noReflectTextRows.add(text)
    println(text)
}

private class SortObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseCharSequenceSortedSet() {
    val b = StringBuilder("bcaa")
    val s: CharSequence = b
    val sorted: java.util.SortedSet<Char> = s.toSortedSet()
    println(sorted); println(sorted.first()); println(sorted.last()); println(sorted.comparator() == null)
    println(sorted.headSet('c')); println(sorted.tailSet('b')); println(sorted.subSet('a','c'))
    b.append('d'); sorted.add('x'); println(sorted); println(b)
    val empty: CharSequence = ""; val e = empty.toSortedSet(); println(e.isEmpty()); e.add('q'); println(e)
    val observed = SortObserved("baab"); println(observed.toSortedSet()); println("${observed.lengths}:${observed.reads}")
    val surrogate: CharSequence = "😀A😀"; val ss = surrogate.toSortedSet(); println(ss.size); println(ss.first().code); println(ss.last().code)
}

private fun caseTextSetMaterializationWithoutReflect() {
    val empty: CharSequence = ""
    val sequence: CharSequence = StringBuilder("bcabbc")
    val unbound: (CharSequence) -> Set<Char> = CharSequence::toSet
    val bound: () -> Set<Char> = sequence::toSet
    println(unbound(empty) === emptySet<Char>())
    println(unbound("z"))
    println(bound())
}

private class MaterialObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseCharSequenceMutableMaterialization() {
    val b = StringBuilder("baab")
    val s: CharSequence = b
    val a: MutableList<Char> = s.toMutableList()
    val h: HashSet<Char> = s.toHashSet()
    println(a); println(h.contains('a')); println(h.contains('b')); println(h.size)
    a.add('x'); h.remove('b'); h.add('x'); b.append('q'); println(a); println(h.contains('x')); println(h.contains('b')); println(b)
    val empty: CharSequence = ""; val l = empty.toMutableList(); val k = empty.toHashSet(); l.add('Z'); k.add('Z'); println(l); println(k.contains('Z'))
    val x = MaterialObserved("abc"); println(x.toMutableList()); println("${x.lengths}:${x.reads}")
    val y = MaterialObserved("aba"); val ys = y.toHashSet(); println(ys.size); println("${y.lengths}:${y.reads}")
    val z: CharSequence = "😀"; val units = z.toMutableList(); println(units[0].code); println(units[1].code); println(z.toHashSet().size)
}

private fun caseTextListMaterializationWithoutReflect() {
    val empty: CharSequence = ""
    val one: CharSequence = "a"
    val text: CharSequence = StringBuilder("abc")
    val list: (CharSequence) -> List<Char> = CharSequence::toList
    val pairs: ((Char, Char) -> String) -> List<String> = text::zipWithNext
    println(list(empty) === emptyList<Char>())
    println(list(one))
    println(pairs { a, b -> a.toString() + b })
    println(one.zipWithNext { _, _ -> "unexpected" } === emptyList<String>())
}

private class SliceObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    var slices = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
        slices++
        val answer = StringBuilder()
        var index = startIndex
        while (index < endIndex) { answer.append(value[index]); index++ }
        return answer.toString()
    }
    override fun toString(): String = "not-content"
}
private fun caseCharSequenceCountSlices() {
    val a: CharSequence = StringBuilder("abcd")
    println(a.take(n=2)); println(a.takeLast(2)); println(a.drop(2)); println(a.dropLast(2))
    println(a.take(Int.MAX_VALUE)); println(a.takeLast(Int.MAX_VALUE)); println(a.drop(Int.MAX_VALUE).length); println(a.dropLast(Int.MAX_VALUE).length)
    println(a.take(0).length); println(a.takeLast(0).length); println(a.drop(0)); println(a.dropLast(0))
    val e: CharSequence = ""; println(e.take(1).length); println(e.dropLast(1).length)
    val emoji: CharSequence = "😀"; println(emoji.take(1)[0].code); println(emoji.takeLast(1)[0].code)
    try { a.take(-1) } catch(x: IllegalArgumentException) { println(x.message) }
    try { a.takeLast(-2) } catch(x: IllegalArgumentException) { println(x.message) }
    try { a.drop(-3) } catch(x: IllegalArgumentException) { println(x.message) }
    try { a.dropLast(-4) } catch(x: IllegalArgumentException) { println(x.message) }
    val x = SliceObserved("abc"); println(x.take(2)); println("${x.lengths}:${x.reads}:${x.slices}")
    val y = SliceObserved("abc"); println(y.takeLast(2)); println("${y.lengths}:${y.reads}:${y.slices}")
    val z = SliceObserved("abc"); println(z.drop(2)); println("${z.lengths}:${z.reads}:${z.slices}")
    val w = SliceObserved("abc"); println(w.dropLast(2)); println("${w.lengths}:${w.reads}:${w.slices}")
    val s: String = "abc"; val p: String = s.take(1); val q: String = s.dropLast(1); println(p); println(q)
}

private fun casePredicateSlicesWithoutReflect() {
    val text = "a😀b"
    val sequence: CharSequence = StringBuilder(text)
    val leading: (String, (Char) -> Boolean) -> String = String::takeWhile
    val trailing: ((Char) -> Boolean) -> CharSequence = sequence::dropLastWhile
    println(leading(text) { it != '\uD83D' })
    println(trailing { it != '\uD83D' }.length)
    println(text.takeLastWhile { it != '\uDE00' })
    println(sequence.dropWhile { it != '\uDE00' }.length)
}

private fun caseFilteringWithoutReflect() {
    val text = "a😀b"
    val sequence: CharSequence = StringBuilder(text)
    val filter: (String, (Char) -> Boolean) -> String = String::filter
    val indexed: ((Int, Char) -> Boolean) -> CharSequence = sequence::filterIndexed
    println(filter(text) { it == 'a' || it == 'b' })
    val result = indexed { i, _ -> i == 0 || i == 3 }
    println(result is StringBuilder)
    println(result)
    println(sequence.filterNot { it == 'a' || it == 'b' })
}

private class VisitedText(private val value: String) : CharSequence {
    override val length: Int get() = value.length
    override fun get(index: Int): Char = value[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.subSequence(startIndex, endIndex)
}

private fun caseCharSequenceVisitingWithoutReflect() {
    val input = VisitedText("a😀")
    val general: CharSequence = input
    val forEach: ((Char) -> Unit) -> Unit = general::forEach
    val onEachIndexed: (VisitedText, (Int, Char) -> Unit) -> VisitedText = VisitedText::onEachIndexed
    val visited = StringBuilder()
    forEach { if (it == 'a') visited.append(it) }
    println(visited)
    val returned = onEachIndexed(input) { i, c -> if (c == '\uDE00') println(i) }
    println(returned === input)
    val kept: VisitedText = input.onEach { if (it == '\uD83D') println("high") }
    println(kept === input)
}

private fun caseCharSequenceQuantifiersWithoutReflect() {
    val input: CharSequence = StringBuilder("ab😀")
    val any: (CharSequence) -> Boolean = CharSequence::any
    val none: () -> Boolean = input::none
    val all: (CharSequence, (Char) -> Boolean) -> Boolean = CharSequence::all
    val count: ((Char) -> Boolean) -> Int = input::count
    println(any(""))
    println(none())
    println(all(input) { it != '\uD83D' })
    println(count { it == '\uD83D' || it == '\uDE00' })
    println(input.any(predicate = { it == 'a' }))
    println(input.none(predicate = { it == 'x' }))
}

private fun caseTextCallableReferencesWithoutReflect() {
    val f = String::trimIndent
    observeNoReflectText(listOf("  a", "  b").map(f))
    observeNoReflectText(listOf("a", "b").map(String::uppercase))
    observeNoReflectText(listOf(" a ", " b ").map(String::trim))
    observeNoReflectText(listOf("abc").map(String::reversed))
    observeNoReflectText(listOf("", "a").map(String::isEmpty))
    observeNoReflectText(listOf(" ", "a").map(String::isNotBlank))
    observeNoReflectText(listOf("a\nb").map(String::lines))
    observeNoReflectText(listOf("1a").map(String::toIntOrNull))
    observeNoReflectText(listOf("a").map(String::encodeToByteArray).map { it.size })
    val encodeAll: (String, Int, Int, Boolean) -> ByteArray = String::encodeToByteArray
    observeNoReflectText(encodeAll("abc", 1, 3, false).toList())
    val encodeFrom: (String, Int) -> ByteArray = String::encodeToByteArray
    observeNoReflectText(encodeFrom("abc", 1).toList())
    val take: (String, Int) -> String = String::take
    observeNoReflectText(take("hello", 2))
    val bound = "hello"::take
    observeNoReflectText(bound(3))
    val upper: () -> String = "abc"::uppercase
    observeNoReflectText(upper())
    val trimChars: (String, CharArray) -> String = String::trim
    observeNoReflectText(trimChars("xxaxx", charArrayOf('x')))
    val trimStartChars: (String, CharArray) -> String = String::trimStart
    val sample = "xyhelloyx"
    val trimEndChars: (CharArray) -> String = sample::trimEnd
    val chars = charArrayOf('x', 'y')
    observeNoReflectText(trimStartChars(sample, chars))
    observeNoReflectText(trimEndChars(chars))
    observeNoReflectText(trimEndChars(charArrayOf()))
    observeNoReflectText(listOf("  |x").map(String::trimMargin))
    observeNoReflectText(listOf("x").map(String::prependIndent))
    observeNoReflectText(listOf("  |x").map(String::replaceIndentByMargin))
    observeNoReflectText(listOf("12").map(String::toInt))
    val pad: (String, Int) -> String = String::padStart
    observeNoReflectText(pad("7", 3))
    val before: (String, String) -> String = String::substringBefore
    observeNoReflectText(before("a.b", ".") + "|" + before("ab", "."))
    apply(String::trimIndent)
    observeNoReflectText(String::trimIndent == String::trimIndent)
    observeNoReflectText(String::trimIndent)
    check(noReflectTextRows == listOf(
        "[a, b]", "[A, B]", "[a, b]", "[cba]", "[true, false]", "[false, true]",
        "[[a, b]]", "[null]", "[1]", "[98, 99]", "[98, 99]", "he",
        "hel", "ABC", "a", "helloyx", "xyhello", "xyhelloyx", "[x]", "[    x]", "[x]",
        "[12]", "  7", "a|ab", "true", "function trimIndent (Kotlin reflection is not available)"
    ))
    casePrivateJvmTextInlineBodies()
}

private class IndexedObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseCharSequenceIndexedEndpoints() {
    val c: CharSequence = StringBuilder("x😀z")
    println(c.elementAt(index = 0)); println(c.elementAt(1).code); println(c.getOrNull(2)?.code); println(c.elementAtOrNull(3)?.code)
    println(c.getOrNull(-1)); println(c.elementAtOrNull(4)); println(c.getOrNull(Int.MAX_VALUE)); println(c.elementAtOrNull(Int.MIN_VALUE))
    try { c.elementAt(4) } catch(e: IndexOutOfBoundsException) { println("bounds") }
    val e: CharSequence = ""
    println(e.getOrNull(0)); println(e.elementAtOrNull(0))
    val a = IndexedObserved("ab")
    println(a.elementAt(0)); println("${a.lengths}:${a.reads}")
    println(a.getOrNull(-1)); println("${a.lengths}:${a.reads}")
    println(a.getOrNull(1)); println("${a.lengths}:${a.reads}")
    println(a.elementAtOrNull(2)); println("${a.lengths}:${a.reads}")
    println(a.elementAtOrNull(-1)); println("${a.lengths}:${a.reads}")
}

private fun caseCharSequencePredicateSearchWithoutReflect() {
    val text: CharSequence = StringBuilder("abcb")
    val first: (CharSequence, (Char) -> Boolean) -> Char = CharSequence::first
    val last: ((Char) -> Boolean) -> Char? = text::lastOrNull
    val single: (CharSequence, (Char) -> Boolean) -> Char? = CharSequence::singleOrNull
    println(first(text) { it == 'b' })
    println(last { it == 'x' })
    println(single(text) { it == 'b' })
    println(text.indexOfFirst { it == 'b' })
    println(text.indexOfLast { it == 'b' })
    try { text.single { it == 'b' } } catch (e: IllegalArgumentException) { println(e.message) }
}

private var capturedReceiverEvaluations = 0
private fun privateExtensionReceiver(): String {
    capturedReceiverEvaluations++
    return "receiver"
}

private fun String.privateAppendNumber(value: Int): String = this + ":" + value
private fun String.privateWideMeasure(value: Long): Long = length + value
private fun String.privateNote() { println(this) }

private fun casePrivateExtensionReferencesWithoutReflect() {
    val unbound = String::privateAppendNumber
    val bound = privateExtensionReceiver()::privateAppendNumber
    val wide: (String, Long) -> Long = String::privateWideMeasure
    val note: () -> Unit = "unit"::privateNote
    println(unbound("text", 1))
    println(bound(2))
    println(bound(3))
    println(capturedReceiverEvaluations)
    println(wide("x", 4_294_967_301))
    note()
    println(unbound.name)
}

private fun caseCharSequenceFoldsAndReductionsWithoutReflect() {
    val text: CharSequence = StringBuilder("abc")
    val right: (CharSequence, String, (Char, String) -> String) -> String = CharSequence::foldRight
    val nullable: ((Char, Char) -> Char) -> Char? = text::reduceOrNull
    println(text.foldIndexed("") { index, value, c -> value + index + c })
    println(right(text, "!") { c, value -> c + value })
    println(nullable { _, c -> c })
    println(text.reduceRightIndexed { index, c, value -> if (index == 0) c else value })
    println("".reduceRightOrNull { _, _ -> 'x' })
}

private class MappingInput : CharSequence {
    var lengthReads = 0
        private set

    override val length: Int
        get() {
            lengthReads++
            return 1
        }

    override fun get(index: Int): Char = 'x'
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = "x"
}

private fun caseCharSequenceMappingWithoutReflect() {
    val text: CharSequence = StringBuilder("a😀")
    val bound: ((Int, Char) -> String?) -> List<String> = text::mapIndexedNotNull
    val unbound: (CharSequence, (Char) -> String) -> List<String> = CharSequence::map
    println(bound { i, c -> if (c == '\uD83D') null else i.toString() })
    println(unbound(text) { c -> if (c == '\uDE00') "low" else "other" })
    println(text.mapIndexed { index, c -> if (c == 'a') index else -index })
    println(text.mapNotNull { c -> if (c == 'a') "first" else null })
    println("".mapNotNull { c -> c })
    val sized = MappingInput()
    val unsized = MappingInput()
    println(sized.map { sized.lengthReads })
    println(unsized.mapNotNull { unsized.lengthReads })
}

private fun caseCharSequenceFlatMapWithoutReflect() {
    val text: CharSequence = StringBuilder("ab")
    val bound: ((Char) -> Iterable<String>) -> List<String> = text::flatMap
    val unbound: (CharSequence, (Char) -> Iterable<Int?>) -> List<Int?> = CharSequence::flatMap
    println(bound { c -> if (c == 'a') listOf("X", "Y") else object : Iterable<String> {
        override fun iterator(): Iterator<String> = listOf("Z").iterator()
    } })
    println(unbound(text) { c -> if (c == 'a') listOf(1, null) else emptyList() })
    println("".flatMap { listOf(it) })
}

private fun caseCharISOControlBoundaries() {
    var count = 0
    for (code in 0..65535) {
        if (code.toChar().isISOControl()) {
            println(code)
            count++
        }
    }
    println(count)
}

fun main() {
    println("[char_iso_control_boundaries]")
    caseCharISOControlBoundaries()
    println("[text_set_materialization_without_reflect]")
    caseTextSetMaterializationWithoutReflect()
    println("[char_sequence_sorted_set]")
    caseCharSequenceSortedSet()
    println("[text_list_materialization_without_reflect]")
    caseTextListMaterializationWithoutReflect()
    println("[char_sequence_mutable_materialization]")
    caseCharSequenceMutableMaterialization()
    println("[text_predicate_slices_without_reflect]")
    casePredicateSlicesWithoutReflect()
    println("[char_sequence_count_slices]")
    caseCharSequenceCountSlices()
    println("[text_filtering_without_reflect]")
    caseFilteringWithoutReflect()
    println("[char_sequence_visiting_without_reflect]")
    caseCharSequenceVisitingWithoutReflect()
    println("[char_sequence_quantifiers_without_reflect]")
    caseCharSequenceQuantifiersWithoutReflect()
    println("[text_callable_references_without_reflect]")
    caseTextCallableReferencesWithoutReflect()
    println("[char_sequence_predicate_search_without_reflect]")
    caseCharSequencePredicateSearchWithoutReflect()
    println("[char_sequence_indexed_endpoints]")
    caseCharSequenceIndexedEndpoints()
    println("[private_extension_references_without_reflect]")
    casePrivateExtensionReferencesWithoutReflect()
    println("[char_sequence_folds_and_reductions_without_reflect]")
    caseCharSequenceFoldsAndReductionsWithoutReflect()
    println("[char_sequence_mapping_without_reflect]")
    caseCharSequenceMappingWithoutReflect()
    println("[char_sequence_flat_map_without_reflect]")
    caseCharSequenceFlatMapWithoutReflect()
}
