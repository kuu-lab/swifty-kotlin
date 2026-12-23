#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedClassifierSelectionTests {
    @Test
    func firstTierInheritedNestedConstructorResolves() throws {
        let ctx = try semaContext(from: """
        open class Base { class Entry(val inner: Int) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func grandparentTierIsReachedWhenParentDeclaresNoNestedClassifier() throws {
        let ctx = try semaContext(from: """
        open class GrandBase { class Entry(val inner: Int) }
        open class Base : GrandBase()
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nearerTierShadowsDeeperTierForSameNestedName() throws {
        let ctx = try semaContext(from: """
        open class GrandBase { class Entry(val deep: String) }
        open class Base : GrandBase() { class Entry(val inner: Int) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func privateOnlyTierContinuesIntoGrandparent() throws {
        let ctx = try semaContext(from: """
        open class GrandBase { class Entry(val inner: Int) }
        open class Base : GrandBase() { private class Entry(val secret: String) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func protectedNestedClassifierIsAccessibleFromSubclass() throws {
        let ctx = try semaContext(from: """
        open class Base { protected class Entry(val inner: Int) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    private func invokeOwnerNames(in source: String) throws -> [String] {
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = ast.arena.exprs.indices.compactMap { index -> String? in
            let id = ExprID(rawValue: Int32(index))
            guard sema.bindings.isInvokeOperatorCall(id),
                  let binding = sema.bindings.callBinding(for: id),
                  let ownerID = sema.symbols.parentSymbol(for: binding.chosenCallee),
                  let owner = sema.symbols.symbol(ownerID)
            else {
                return nil
            }
            return ctx.interner.resolve(owner.name)
        }
        return names
    }

    @Test
    func nestedObjectSelfInvokeIsSelected() throws {
        let names = try invokeOwnerNames(in: """
        interface Contract {
            object Entry { operator fun invoke(text: String): String = "obj:" + text }
        }
        fun value(): String = Contract.Entry("inner")
        """)
        #expect(names == ["Entry"])
    }

    @Test
    func companionBlockInvokeWinsBeforeSourceCompanionObject() throws {
        let names = try invokeOwnerNames(in: """
        interface Contract {
            class Entry {
                companion { operator fun invoke(text: String): String = "block:" + text }
                companion object { operator fun invoke(text: String): String = "object:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """)
        #expect(names == ["$CompanionBlocks"])
    }

    @Test
    func nonOperatorCompanionBlockInvokeDoesNotStopCompanionObjectLookup() throws {
        let names = try invokeOwnerNames(in: """
        interface Contract {
            class Entry {
                companion { fun invoke(text: String): String = "block:" + text }
                companion object { operator fun invoke(text: String): String = "object:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """)
        #expect(names == ["Companion"])
    }

    @Test
    func invisibleOnlyFirstOperatorSetStopsBeforeSourceCompanionObject() throws {
        let ctx = makeContextFromSource("""
        interface Contract {
            class Entry {
                companion { private operator fun invoke(text: String): String = "block:" + text }
                companion object { operator fun invoke(text: String): String = "object:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0040"], "\(ctx.diagnostics.diagnostics)")
    }
}
#endif
