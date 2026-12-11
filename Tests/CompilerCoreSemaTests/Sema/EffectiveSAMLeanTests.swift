#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct EffectiveSAMLeanTests {
    @Test
    func genericDiamondSelectsTheMoreSpecificOwner() throws {
        let ctx = try semaContext(from: """
        interface Root<T> { fun run(value: T): T }
        interface Left : Root<Int> { override fun run(value: Int): Int }
        interface Right : Root<Int>
        fun interface Diamond : Right, Left
        fun create(): Diamond = Diamond { value -> value }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let diamond = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Diamond")]))
        let left = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Left")]))
        let method = try #require(TypeCheckHelpers().effectiveSamAbstractMethod(
            for: diamond, symbols: sema.symbols, types: sema.types
        ))
        #expect(sema.symbols.parentSymbol(for: method) == left)
    }

    @Test
    func concreteMembersCoverInheritedFunctionAndProperty() throws {
        _ = try semaContext(from: """
        interface Base {
            val value: Int
            fun fallback(): Int
            fun run(): Int
        }
        fun interface Covered : Base {
            override val value: Int get() = 7
            override fun fallback(): Int = 9
        }
        fun create(): Covered = Covered { 42 }
        """, includeStdlib: false)
    }

    @Test
    func inheritedAbstractPropertyPreventsSAMConversion() throws {
        _ = try semaContext(from: """
        interface Base {
            val value: Int
            fun run(): Int
        }
        fun interface Rejected : Base
        """, expecting: [.error("KSWIFTK-SEMA-0406")], includeStdlib: false)
    }

    @Test
    func distinctRequirementsAndZeroRequirementsAreRejected() throws {
        _ = try semaContext(from: """
        interface Base { fun run(): Int }
        interface Overload { fun run(value: Int): Int }
        fun interface Multiple : Base, Overload
        fun interface Empty : Base { override fun run(): Int = 0 }
        """, expecting: [.error("KSWIFTK-SEMA-0406", count: 2)], includeStdlib: false)
    }

    @Test
    func missingRequirementKeysRetainPropertyRejection() {
        let function = SymbolID(rawValue: 1)
        let member = SymbolID(rawValue: 2)
        let candidates = [function, member]
        #expect(LeanParser.effectiveSAMMethod(
            concreteKeys: [0], candidates: candidates,
            requirement: { ($0 == function ? 1 : 0, false) },
            owner: { _ in nil }, isSubtype: { _, _ in false }
        ) == function)
        #expect(LeanParser.effectiveSAMMethod(
            concreteKeys: [0], candidates: candidates,
            requirement: { ($0 == function ? 1 : 0, $0 == member) },
            owner: { _ in nil }, isSubtype: { _, _ in false }
        ) == nil)
    }
}
#endif
