@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IteratorCharSequenceClassificationTests {
    @Test
    func typedStringAndCharSequenceClassificationLeavesNominalIteratorSeparate() throws {
        let context = try kirContext(from: """
        class Text(private val value: String) : CharSequence {
            override val length: Int get() = value.length
            override fun get(index: Int): Char = value[index]
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
        }
        class Counter(private val end: Int) {
            operator fun iterator(): CounterIterator = CounterIterator(end)
        }
        class CounterIterator(private val end: Int) {
            private var current: Int = 0
            operator fun hasNext(): Boolean = current < end
            operator fun next(): Int { val old = current; current += 1; return old }
        }
        fun stringLoop(s: String): Int { var count = 0; for (c in s) { count += c.code }; return count }
        fun charSequenceLoop(s: CharSequence): Int { var count = 0; for (c in s) { count += c.code }; return count }
        fun customTextLoop(s: Text): Int { var count = 0; for (c in s) { count += c.code }; return count }
        fun nullableLoop(s: CharSequence?): Int { if (s == null) return 0; var count = 0; for (c in s) { count += c.code }; return count }
        fun nominalLoop(counter: Counter): Int { var count = 0; for (x in counter) { count += x }; return count }
        fun rangeLoop(n: Int): Int { var count = 0; for (x in 0..n) { count += x }; return count }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let types = sema.types
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let lowerer = driver.controlFlowLowerer
        let charSequence = try #require(types.charSequenceInterfaceSymbol)
        let text = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Text")]))
        let counter = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Counter")]))
        let sequenceType = types.make(.classType(ClassType(classSymbol: charSequence, args: [])))
        let textType = types.make(.classType(ClassType(classSymbol: text, args: [])))
        let counterType = types.make(.classType(ClassType(classSymbol: counter, args: [])))
        #expect(lowerer.isCharSequenceLike(types.stringType, sema: sema))
        #expect(lowerer.isCharSequenceLike(sequenceType, sema: sema))
        #expect(lowerer.isCharSequenceLike(textType, sema: sema))
        #expect(lowerer.isCharSequenceLike(types.makeNonNullable(types.makeNullable(textType)), sema: sema))
        #expect(!lowerer.isCharSequenceLike(counterType, sema: sema))
        #expect(!lowerer.isCharSequenceLike(types.intType, sema: sema))
        let module = try #require(context.kir)
        let nominal = try findKIRFunctionBody(named: "nominalLoop", in: module, interner: context.interner)
        let calls = extractCallees(from: nominal, interner: context.interner)
        #expect(calls.contains("iterator"))
        #expect(calls.contains("hasNext"))
        #expect(calls.contains("next"))
        #expect(!calls.contains("__kk_range_iterator"))
        // A missing interface declaration must not bypass the String fast path.
        types.charSequenceInterfaceSymbol = nil
        #expect(lowerer.isCharSequenceLike(types.stringType, sema: sema))
        #expect(!lowerer.isCharSequenceLike(textType, sema: sema))
    }
}
