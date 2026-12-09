#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension ExpectActualCompatibilityTests {
    @Test
    func leanAbstractMemberFlagsSelectsBodylessOverload() throws {
        let ctx = makeContextFromSource("""
        package sample
        expect abstract class Platform {
            fun read(value: Int): Int
            fun read(value: String): Int
            fun read(value: Long): Int
            fun read(value: Boolean): Int
        }
        """, includeStdlib: false)
        _ = ctx.sourceManager.addFile(
            path: "__bundled_actual_platform.kt",
            contents: Data("""
            package sample
            actual abstract class Platform {
                actual external fun read(value: Long): Int
                actual fun read(value: String): Int = 1
                @kotlin.internal.KsSymbolName("platform_read_bool")
                actual fun read(value: Boolean): Int
                actual fun read(value: Int): Int
            }
            """.utf8),
            origin: .bundledStdlib
        )
        try runSema(ctx)
        assertExpectedDiagnostics([], in: ctx)
        let sema = try #require(ctx.sema)
        let name = ["sample", "Platform", "read"].map { ctx.interner.intern($0) }
        let overloads = sema.symbols.lookupAll(fqName: name).compactMap { sema.symbols.symbol($0) }
        let abstractMembers = overloads.filter {
            $0.flags.contains(.actualDeclaration) && $0.flags.contains(.abstractType)
        }
        #expect(abstractMembers.count == 1)
        let abstractMember = try #require(abstractMembers.first)
        #expect(sema.symbols.functionSignature(for: abstractMember.id)?.parameterTypes == [sema.types.intType])
    }

    @Test
    func leanAbstractMemberFlagsRejectsMismatchedOverload() throws {
        let ctx = try semaContext(from: [
            """
            package sample
            expect abstract class Platform {
                fun read(value: Int): Int
            }
            """,
            """
            package sample
            actual abstract class Platform {
                actual fun read(value: Int): Int = value
                actual fun read(value: String): Int
            }
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0009", containing: "function 'read' without a body must be abstract")],
           includeStdlib: false)
        let sema = try #require(ctx.sema)
        let name = ["sample", "Platform", "read"].map { ctx.interner.intern($0) }
        let overloads = sema.symbols.lookupAll(fqName: name).compactMap { sema.symbols.symbol($0) }
        let actual = try #require(overloads.first {
            $0.flags.contains(.actualDeclaration)
                && sema.symbols.functionSignature(for: $0.id)?.parameterTypes == [sema.types.stringType]
        })
        #expect(!actual.flags.contains(.abstractType))
    }
}
#endif
