#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct AbstractMemberDelegationTraversalLeanMigrationTests {

    private static let semaContext = Result {
        let ctx = makeContextFromSource("""
            open class MapAdapter<K, V>(private val delegate: MutableMap<K, V>) :
                MutableMap<K, V> by delegate
            class InheritedMapAdapter<K, V>(delegate: MutableMap<K, V>) : MapAdapter<K, V>(delegate)

            interface Root { fun read(): Int }
            interface Left : Root
            interface Right : Root
            interface Diamond : Left, Right
            interface Unrelated { fun missing(): Int }
            open class Base(private val delegate: Diamond) : Diamond by delegate
            class Derived(delegate: Diamond) : Base(delegate), Diamond by delegate
            class Missing(delegate: Diamond) : Base(delegate), Diamond by delegate, Unrelated
            """)
        try runSema(ctx)
        return ctx
    }

    private func semaContext() throws -> CompilationContext {
        try Self.semaContext.get()
    }

    @Test
    func delegatedMutableMapCoversMapParentAndSuperclassDelegation() throws {
        let ctx = try semaContext()
        let abstractErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-ABSTRACT")
        #expect(abstractErrors.count == 1, "Got: \(abstractErrors)")
        #expect(abstractErrors.first?.message.contains("missing") == true)
    }

    @Test
    func inheritedDiamondAndRepeatedDelegationOnlyReportUnrelatedMissingMember() throws {
        let ctx = try semaContext()
        let abstractErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-ABSTRACT")
        #expect(abstractErrors.count == 1, "Got: \(abstractErrors)")
        #expect(abstractErrors.first?.message.contains("missing") == true)
    }

}
#endif
