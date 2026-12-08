@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ObjectMemberImportTests {
    private let owner = """
    package sample
    object Owner { fun compare(a: Any?, b: Any?): Boolean = a === b }
    """

    @Test(arguments: [
        ("import sample.Owner.compare as compareValues", "compareValues"),
        ("import sample.Owner.compare", "compare"),
        ("import sample.Owner", "Owner.compare"),
    ])
    func explicitObjectMemberCallsResolve(importAndName: (String, String)) throws {
        let usage = """
        \(importAndName.0)
        fun same(a: Any?, b: Any?): Boolean = \(importAndName.1)(a, b)
        fun main() {}
        """
        let ctx = try kirContext(from: [owner, usage], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func privateObjectMembersRemainInaccessible(aliased: Bool) throws {
        let declaration = owner.replacingOccurrences(of: "fun compare", with: "private fun compare")
        let usage = """
        import sample.Owner.compare\(aliased ? " as compareValues" : "")
        fun same(a: Any?, b: Any?): Boolean = \(aliased ? "compareValues" : "compare")(a, b)
        """
        let ctx = try semaContext(from: [declaration, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0040", atLeast: true)], includeStdlib: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0040", in: diagnosticsForPath(ctx.inputPath(1), in: ctx))
    }

    @Test
    func objectWildcardImportRemainsRejected() throws {
        let usage = """
        import sample.Owner.*
        fun same(a: Any?, b: Any?): Boolean = compare(a, b)
        """
        let ctx = try semaContext(from: [owner, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0027", atLeast: true)], includeStdlib: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0027", in: diagnosticsForPath(ctx.inputPath(1), in: ctx))
    }

    @Test
    func importedMemberExtensionStillRequiresExtensionReceiver() throws {
        let declaration = """
        package sample
        object Owner { fun Owner.value(): Int = 42 }
        """
        let usage = """
        import sample.Owner.value as importedValue
        fun read(): Int = importedValue()
        """
        let ctx = try semaContext(from: [declaration, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0002", in: diagnosticsForPath(ctx.inputPath(1), in: ctx))
    }
}
