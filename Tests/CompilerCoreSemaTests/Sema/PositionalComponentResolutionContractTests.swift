@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct PositionalComponentResolutionContractTests {
    @Test
    func declarationsAndLoopsBindVisibleMemberAndLexicalExtension() throws {
        let ctx = try semaContext(from: """
        class Parts {
            operator fun component1(): Int = 1
        }
        operator fun Parts.component1(): String = "shadowed"
        operator fun Parts.component2(): String = "extension"
        fun declaration(p: Parts): String {
            val (n, text) = p
            val checked: Int = n
            return text
        }
        fun loop(xs: Array<Parts>): String {
            for ((n, text) in xs) {
                val checked: Int = n
                return text
            }
            return ""
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let member = try #require(ctx.symbol("Parts.component1"))
        let extensionSymbol = try #require(ctx.symbol("component2"))
        let records = sema.bindings.destructuringComponentCallees.values
        #expect(records.count == 2)
        for record in records {
            #expect(record == [0: member, 1: extensionSymbol])
        }
    }

    @Test
    func missingAndNonOperatorComponentsKeepDistinctDiagnostics() throws {
        let ctx = try semaContext(from: """
        class Missing
        class NonOperator { fun component1(): Int = 1 }
        fun badDeclaration(p: Missing) { val (x) = p }
        fun badLoop(xs: Array<Missing>) { for ((x) in xs) {} }
        fun nonOperatorDeclaration(p: NonOperator) { val (x) = p }
        fun nonOperatorLoop(xs: Array<NonOperator>) { for ((x) in xs) {} }
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0086", severity: .error).count == 1)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0087", severity: .error).count == 1)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0432", severity: .error).count == 2)
    }
}
