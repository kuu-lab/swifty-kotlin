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
    func bootstrapRangeRandomRequiresADeclaration() throws {
        _ = try semaContext(from: """
        fun defaultChoice() = (2..2).random()
        fun maybeChoice() = (2L..2L).randomOrNull()
        fun seededChoice() = (2u..2u).random(1)
        fun steppedChoice() = (2..4 step 2).randomOrNull()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 4)], includeStdlib: false)

        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class UIntRange
            fun UIntRange.random(): UInt = 2u
            fun UIntRange.randomOrNull(seed: Int): UInt? = 2u
            """,
            """
            fun defaultChoice(range: UIntRange): UInt = range.random()
            fun suppliedChoice(range: UIntRange?): UInt? = range?.randomOrNull(seed = 1)
            """,
        ], includeStdlib: false)
    }

}
