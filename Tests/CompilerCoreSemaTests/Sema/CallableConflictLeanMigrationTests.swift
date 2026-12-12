#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CallableConflictLeanMigrationTests {
    private static let sourceConflict = ExpectedDiagnostic.error(
        "KSWIFTK-SEMA-0001", containing: "Conflicting overloads: callable declarations have the same signature"
    )
    private static let jvmConflict = ExpectedDiagnostic.error(
        "KSWIFTK-SEMA-0001", containing: "Duplicate JVM-erased callable declaration"
    )

    @Test
    func sourceComparisonNormalizesOnlyTheReceiver() throws {
        _ = try semaContext(from: """
        class Value
        fun Value.pick() {}
        fun Value?.pick() {}
        fun accept(value: Value) {}
        fun accept(value: Value?) {}
        """, expecting: [Self.sourceConflict], includeStdlib: false)
    }

    @Test
    func jvmComparisonErasesNullableMemberParameterTypes() throws {
        let source = """
        class Value
        class Owner {
            fun pick(value: Value) {}
            fun pick(value: Value?) {}
        }
        """
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try runSema(ctx)
        assertExpectedDiagnostics([Self.jvmConflict], in: ctx)
    }

    @Test
    func expectAndActualFunctionsKeepTheirSeparateHeaders() throws {
        let ctx = try semaContext(from: [
            "expect fun answer(): Int",
            "actual fun answer(): Int = 42",
        ], includeStdlib: false)
        let symbols = try #require(ctx.sema?.symbols)
        let declarations = symbols.lookupAll(fqName: [ctx.interner.intern("answer")])
            .compactMap { symbols.symbol($0) }
        let expected = try #require(declarations.first { $0.flags.contains(.expectDeclaration) })
        let actual = try #require(declarations.first { $0.flags.contains(.actualDeclaration) })
        #expect(symbols.actualSymbol(for: expected.id) == actual.id)
    }

    @Test
    func privateTopLevelFunctionsInDifferentJVMFilesDoNotConflict() throws {
        try withTemporaryFiles(contents: [
            "package demo\nprivate fun answer(): Int = 1",
            "package demo\nprivate fun answer(): Int = 2",
        ]) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .jvmJar, includeStdlib: false)
            try runSema(ctx)
            assertExpectedDiagnostics([], in: ctx)
        }
    }

    @Test
    func jvmImportedStubsCanDifferOnlyByReturnType() throws {
        let path = "<kswiftk-jvm-import>/callable-conflict.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .jvmJar, includeStdlib: false)
        let source = """
        class Owner {
            fun answer(): Int = 42
            fun answer(): String = "42"
        }
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        assertExpectedDiagnostics([], in: ctx)
        let symbols = try #require(ctx.sema?.symbols)
        let name = ["Owner", "answer"].map(ctx.interner.intern)
        #expect(symbols.lookupAll(fqName: name).count == 2)
    }

    @Test(arguments: [false, true])
    func syntheticFallbackExemptsOnlyMixedPairs(jvm: Bool) throws {
        let source = LeanParser.CallableConflictDeclaration(
            flags: [], isPrivate: false, isTopLevel: true, isBundledStdlib: false
        )
        let synthetic = LeanParser.CallableConflictDeclaration(
            flags: [.synthetic], isPrivate: false, isTopLevel: true, isBundledStdlib: false
        )
        #expect(LeanParser.callableConflictComparison(
            incoming: source, existing: synthetic, isJVM: jvm, importedStub: false, differentFiles: false
        ) == .skip)
        #expect(LeanParser.callableConflictComparison(
            incoming: synthetic, existing: synthetic, isJVM: jvm, importedStub: false, differentFiles: false
        ) == (jvm ? .jvmErased : .source))
    }

    @Test(arguments: [false, true])
    func bundledSourcesAreExemptOnlyFromSourceComparison(jvm: Bool) throws {
        let stdlib = "<stdlib>/callable-conflict.kt"
        let user = "/callable-conflict.kt"
        let ctx = makeCompilationContext(inputs: [stdlib, user], emit: jvm ? .jvmJar : .kirDump, includeStdlib: false)
        _ = ctx.sourceManager.addFile(
            path: stdlib, contents: Data("package demo\nfun answer(): Int = 1".utf8), origin: .bundledStdlib
        )
        _ = ctx.sourceManager.addFile(
            path: user, contents: Data("package demo\nfun answer(): Int = 2".utf8)
        )
        try runSema(ctx)
        assertExpectedDiagnostics(jvm ? [Self.jvmConflict] : [], in: ctx)
    }
}
#endif
