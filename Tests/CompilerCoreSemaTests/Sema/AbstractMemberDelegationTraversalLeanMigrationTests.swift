#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct AbstractMemberDelegationTraversalLeanMigrationTests {
    private struct NodeRow {
        let id: UInt64
        let kind: UInt64
        let supertypes: [UInt64]
        let delegatedInterfaces: [UInt64]
    }

    private func encode(_ rows: [NodeRow]) -> [UInt64] {
        var values: [UInt64] = [UInt64(rows.count)]
        for row in rows {
            values.append(row.id)
            values.append(row.kind)
            values.append(UInt64(row.supertypes.count))
            values.append(contentsOf: row.supertypes)
            values.append(UInt64(row.delegatedInterfaces.count))
            values.append(contentsOf: row.delegatedInterfaces)
        }
        return values
    }

    @Test
    func leanTraversalDeduplicatesClassDiamondsAndInterfaceCycles() throws {
        let rows = [
            NodeRow(id: 0, kind: 1, supertypes: [2, 3, 2], delegatedInterfaces: [1, 1]),
            NodeRow(id: 1, kind: 2, supertypes: [], delegatedInterfaces: []),
            NodeRow(id: 2, kind: 1, supertypes: [4], delegatedInterfaces: [6, 6]),
            NodeRow(id: 3, kind: 1, supertypes: [4], delegatedInterfaces: [6]),
            NodeRow(id: 4, kind: 1, supertypes: [2], delegatedInterfaces: []),
            NodeRow(id: 6, kind: 2, supertypes: [7, 8, 6], delegatedInterfaces: []),
            NodeRow(id: 7, kind: 2, supertypes: [9], delegatedInterfaces: []),
            NodeRow(id: 8, kind: 2, supertypes: [9], delegatedInterfaces: []),
            NodeRow(id: 9, kind: 2, supertypes: [6], delegatedInterfaces: []),
        ]
        let plan = try #require(LeanAbstractMemberDelegationTraversal.plan(
            rootClass: SymbolID(rawValue: 0),
            symbolCount: 10,
            encodedNodes: encode(rows)
        ))

        #expect(plan.pairs.map { [$0.declaringClass.rawValue, $0.interface.rawValue] }.flatMap { $0 } == [
            0, 1, 0, 1, 2, 6, 2, 6, 3, 6,
        ])
        #expect(plan.delegatedNominals == Set([1, 6, 7, 8, 9].map { SymbolID(rawValue: Int32($0)) }))
    }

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
        let abstractErrors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-ABSTRACT" }
        #expect(abstractErrors.count == 1, "Got: \(abstractErrors)")
        #expect(abstractErrors.first?.message.contains("missing") == true)
    }

    @Test
    func inheritedDiamondAndRepeatedDelegationOnlyReportUnrelatedMissingMember() throws {
        let ctx = try semaContext()
        let abstractErrors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-ABSTRACT" }
        #expect(abstractErrors.count == 1, "Got: \(abstractErrors)")
        #expect(abstractErrors.first?.message.contains("missing") == true)
    }

}
#endif
