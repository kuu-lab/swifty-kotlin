#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct ProjectedIndexedSetterResolutionTests {
    @Test func projectedSetterUsesLexicalOperatorButWritableMembersStillWin() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            operator fun set(index: Int, value: T) {}
        }
        operator fun Holder<out String>.set(index: Int, value: String) {}
        operator fun Holder<*>.set(index: Int, value: Int) {}
        fun projected(h: Holder<out String>) { h[0] = "extension" }
        fun starred(h: Holder<*>) { h[0] = 42 }
        fun invariant(h: Holder<String>) { h[0] = "member" }
        fun contravariant(h: Holder<in String>) { h[0] = "member" }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let setters = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)
        }.filter { ctx.interner.resolve($0.name) == "set" }
        #expect(setters.count == 4)
        #expect(setters.filter { $0.fqName.count == 1 }.count == 2)
        #expect(setters.filter { $0.fqName.count == 2 }.count == 2)
    }

    @Test func projectedSetterStillRejectsAnUnrelatedExtension() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            operator fun set(index: Int, value: T) {}
        }
        operator fun Holder<out String>.set(index: Int, value: String) {}
        fun rejected(h: Holder<out Int>) { h[0] = 42 }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-VAR-OUT", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}
#endif
