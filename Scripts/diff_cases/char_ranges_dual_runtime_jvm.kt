// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: m22-blank-class-dual-runtime
// These witnesses must link with both runtimes without using either at compilation.

fun caseCharIteratorNext() {
    val next = ('a'..'c').iterator().next()
    val nextChar = ('a'..'c' step 2).iterator().nextChar()
    check(next == 'a')
    check(nextChar == 'a')
    println(next)
    println(nextChar)
}

fun caseOpenEndRangeMembers() {
    val range: OpenEndRange<Char> = 'b'..'d'
    val start = range.start
    val endExclusive = range.endExclusive
    val containsStart = 'b' in range
    val containsOutside = 'e' in range
    val isEmpty = range.isEmpty()
    val empty: OpenEndRange<Char> = 'd'..'b'
    val reversedIsEmpty = empty.isEmpty()
    check(start == 'b')
    check(endExclusive == 'e')
    check(containsStart)
    check(!containsOutside)
    check(!isEmpty)
    check(reversedIsEmpty)
    println(start)
    println(endExclusive)
    println(containsStart)
    println(containsOutside)
    println(isEmpty)
    println(reversedIsEmpty)
}

fun main() {
    println("[char_iterator_next]")
    caseCharIteratorNext()
    println("[open_end_range_members]")
    caseOpenEndRangeMembers()
}
