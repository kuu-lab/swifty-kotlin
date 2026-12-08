@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// BUG-159: top-level signatures must resolve types declared in files that are
/// processed later, independently of the order in which inputs are given.
@Suite
struct CrossFileForwardReferenceSemaTests {
    @Test func topLevelFunctionSignatureResolvesTypeDeclaredInLaterFile() throws {
        let user = """
        fun useB(x: B?): Int = 0
        fun makeB(): B = B()
        fun B.ext(): Int = 0
        val prop: B? = null
        """
        let later = """
        class B
        """
        for sources in [[user, later], [later, user]] {
            let ctx = try semaContext(from: sources)
            assertNoDiagnostic("KSWIFTK-SEMA-0025", in: ctx)
        }
    }

    @Test func classMemberSignatureResolvesTypeDeclaredInLaterFile() throws {
        let user = """
        class A {
            fun make(): Later = Later()
            val value: Later? = null
        }
        """
        let later = """
        class Later
        """
        let ctx = try semaContext(from: [user, later])
        assertNoDiagnostic("KSWIFTK-SEMA-0025", in: ctx)
    }

    @Test func typeAliasResolvesTypeDeclaredInLaterFile() throws {
        let user = """
        typealias Alias = Later
        fun useAlias(x: Alias?): Int = 0
        """
        let later = """
        interface Later
        """
        let ctx = try semaContext(from: [user, later])
        assertNoDiagnostic("KSWIFTK-SEMA-0025", in: ctx)
    }

    @Test func duplicateTopLevelClassAcrossFilesIsStillReported() throws {
        let ctx = try semaContext(from: ["class Dup", "class Dup"], expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-SEMA") })
    }
}
