#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct AbstractMemberDelegationTests {
    @Test func delegationMatchesSpecializedSuspendMemberExtension() throws {
        _ = try semaContext(from: """
        interface Provided<R> { suspend fun R.read(index: Int): String }
        interface Required { suspend fun String.read(index: Int): String }
        class Delegating(delegate: Provided<String>) : Provided<String> by delegate, Required
        """, includeStdlib: false)
    }

    @Test func delegationDiagnosesMismatchedMemberExtensionShapes() throws {
        _ = try semaContext(from: """
        interface Provided { suspend fun String.read(index: Int): String }
        interface DifferentReceiver { suspend fun Int.read(index: Int): String }
        interface NoReceiver { suspend fun read(index: Int): String }
        interface NonSuspend { fun String.read(index: Int): String }
        class WrongReceiver(delegate: Provided) : Provided by delegate, DifferentReceiver
        class MissingReceiver(delegate: Provided) : Provided by delegate, NoReceiver
        class WrongSuspension(delegate: Provided) : Provided by delegate, NonSuspend
        """, expecting: [
            .error("KSWIFTK-SEMA-ABSTRACT", containing: "'WrongReceiver'"),
            .error("KSWIFTK-SEMA-ABSTRACT", containing: "'MissingReceiver'"),
            .error("KSWIFTK-SEMA-ABSTRACT", containing: "'WrongSuspension'"),
        ], includeStdlib: false)
    }

    private static let traversalContext = Result {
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

    private func traversalContext() throws -> CompilationContext {
        try Self.traversalContext.get()
    }

    @Test
    func delegatedMutableMapCoversMapParentAndSuperclassDelegation() throws {
        let ctx = try traversalContext()
        let abstractErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-ABSTRACT")
        #expect(abstractErrors.count == 1, "Got: \(abstractErrors)")
        #expect(abstractErrors.first?.message.contains("missing") == true)
    }

    @Test
    func inheritedDiamondAndRepeatedDelegationOnlyReportUnrelatedMissingMember() throws {
        let ctx = try traversalContext()
        let abstractErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-ABSTRACT")
        #expect(abstractErrors.count == 1, "Got: \(abstractErrors)")
        #expect(abstractErrors.first?.message.contains("missing") == true)
    }
}
#endif
