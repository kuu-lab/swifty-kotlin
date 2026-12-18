#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct InheritedNestedClassifiersLeanMigrationTests {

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
}
#endif
