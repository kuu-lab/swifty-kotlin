@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ComparableCharEscapeLeanMigrationTests {
    @Test
    func semaDistinguishesDirectUsesFromCapturedAndBoxingUses() throws {
        let context = try semaContext(from: """
        fun Comparable<Char>.compareTo(other: Char): Int = 0
        fun Comparable<Char>.touch() {}
        fun consumeComparable(value: Comparable<Char>) {}
        fun fromCall(): Comparable<Char> = 'z'
        fun probe() {
            val charProbeStatement: Comparable<Char> = 'z'
            charProbeStatement
            val charProbeEqual: Comparable<Char> = 'z'
            val equal = charProbeEqual == 'z'
            val charProbeTypeSubject: Comparable<Char> = 'z'
            val check = charProbeTypeSubject is Char
            val charProbeSafeReceiver: Comparable<Char>? = 'z'
            charProbeSafeReceiver?.compareTo('a')
            val charProbeAssertedReceiver: Comparable<Char>? = 'z'
            charProbeAssertedReceiver!!.compareTo('a')
            var charProbeCharWrite: Comparable<Char> = 'z'
            charProbeCharWrite = 'b'
            charProbeCharWrite.compareTo('a')
            val charProbeIdentity: Comparable<Char> = 'z'
            val same = charProbeIdentity === 'z'
            val charProbeMember: Comparable<Char> = 'z'
            charProbeMember.touch()
            val charProbeArgument: Comparable<Char> = 'z'
            consumeComparable(charProbeArgument)
            val charProbeNonChar: Comparable<Char> = fromCall()
            val charProbeCapture: Comparable<Char> = 'z'
            fun nested() { charProbeCapture.compareTo('a') }
            val charProbeCopySource: Comparable<Char> = 'z'
            var charProbeCopyTarget: Comparable<Char> = 'z'
            charProbeCopyTarget = charProbeCopySource
            consumeComparable(charProbeCopyTarget)
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let accepted = sema.bindings.nonEscapingComparableCharLocals.compactMap { symbol in
            sema.symbols.name(of: symbol).map(context.interner.resolve)
        }
        #expect(Set(accepted.filter { $0.hasPrefix("charProbe") }) == Set([
            "charProbeStatement", "charProbeEqual", "charProbeTypeSubject",
            "charProbeSafeReceiver", "charProbeAssertedReceiver", "charProbeCharWrite",
        ]))
    }
}
