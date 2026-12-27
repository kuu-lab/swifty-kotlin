@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
@Suite
struct ULongProgressionMemberDispatchTests {
    @Test
    func unsignedProgressionBridgesPreserveSelectedUserExtensions() throws {
        let ctx = try kirContext(from: """
        package sample
        fun ULongRange.toString(marker: String): String = marker
        fun ULongProgression.hashCode(marker: String): String = marker
        fun ULongRange.iterator(marker: String): String = marker
        fun ULongRange.equals(marker: String, other: String): String = marker + other
        fun customString(r: ULongRange): String = r.toString("local")
        fun customHash(r: ULongProgression): String = r.hashCode("local")
        fun customIterator(r: ULongRange): String = r.iterator("local")
        fun customEquals(r: ULongRange): String = r.equals("local", "!")
        fun normalToString(r: ULongRange): String = r.toString()
        fun normalHash(r: ULongProgression): Int = r.hashCode()
        fun normalIterator(r: ULongRange) = r.iterator()
        fun normalEquals(r: ULongRange): Boolean = r.equals(1uL..3uL)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (custom, normal, name, bridge, arity) in [
            ("customString", "normalToString", "toString", "kk_any_member_to_string", 2),
            ("customHash", "normalHash", "hashCode", "kk_any_member_hashCode", 2),
            ("customIterator", "normalIterator", "iterator", "__kk_ulong_range_iterator", 2),
            ("customEquals", "normalEquals", "equals", "kk_any_member_equals", 3),
        ] {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["sample", name].map(ctx.interner.intern)
            ))
            let customBody = try findKIRFunctionBody(named: custom, in: module, interner: ctx.interner)
            #expect(kirCalls(in: customBody).contains {
                $0.symbol == symbol && ctx.interner.resolve($0.callee) == name && $0.arguments.count == arity
            })
            #expect(!kirCalls(in: customBody).contains { ctx.interner.resolve($0.callee) == bridge })
            let normalBody = try findKIRFunctionBody(named: normal, in: module, interner: ctx.interner)
            #expect(kirCalls(in: normalBody).contains { ctx.interner.resolve($0.callee) == bridge })
        }
    }

}
