@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeZeroArgumentOverloadResolutionTests {
    @Test
    func keepsMembersAheadOfExtensionsAndRanksDefaultedOverloads() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class ULongRange {
                fun isEmpty(marker: Int = 0): Boolean = true
                fun isEmpty(): Boolean = false
            }
            fun ULongRange.isEmpty(): Boolean = true
            """,
            """
            private fun ULongRange.isEmpty(compatible: String = "extension"): Boolean = true
            private fun ULongRange.count(marker: String = "default"): String = marker
            private fun ULongRange.count(): Int = 9
            fun callMember(range: ULongRange): Boolean = range.isEmpty()
            fun callSafeMember(range: ULongRange?): Boolean? = range?.isEmpty()
            fun callExtension(range: ULongRange): Int = range.count()
            fun callNullable(range: ULongRange?): Int? = range?.count()
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let isEmpty = ctx.interner.intern("isEmpty")
        let count = ctx.interner.intern("count")
        var seen = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let name: InternedString
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                name = callee
            default:
                continue
            }
            guard name == isEmpty || name == count else { continue }
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: decl.id))
            #expect(signature.parameterTypes.isEmpty)
            if name == isEmpty {
                #expect(decl.fqName.map(ctx.interner.resolve) == ["kotlin", "ranges", "ULongRange", "isEmpty"])
            }
            seen += 1
        }
        #expect(seen == 4)
    }

    @Test
    func bootstrapScalarRangeOperationsRequireADeclarationWhenUnwired() throws {
        _ = try semaContext(from: """
        fun intSorted() = (1..3).sorted()
        fun intFirst() = ((1..3) step 2).firstOrNull()
        fun uintCount() = (1u..3u).count()
        fun uintReverse() = (1u..3u).reversed()
        fun ulongSum() = (1uL..3uL).sum()
        fun ulongLast() = (1uL..3uL).lastOrNull()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 6)], includeStdlib: false)
    }

}
