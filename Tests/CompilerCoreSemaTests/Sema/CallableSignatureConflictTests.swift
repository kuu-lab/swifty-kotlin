@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation
import TestStdlibCache

@Suite
struct ConstructorFunctionConflictLeanTests {
    private let code = "KSWIFTK-SEMA-0001"
    private let message = "Conflicting declarations: class constructor and top-level function with the same signature."

    @Test(arguments: [EmitMode.kirDump, .jvmJar], [false, true])
    func sourceMatchReportsTheSecondDeclaration(emit: EmitMode, factoryFirst: Bool) throws {
        let constructor = "class Factory(val value: Int)"
        let factory = "fun Factory(value: Int) = 1"
        let declarations = factoryFirst ? [factory, constructor] : [constructor, factory]
        let ctx = try compile(
            declarations.joined(separator: "\n"),
            emit: emit,
            expecting: [.error(code, containing: message)]
        )
        try expectConflictRange(ctx, declaration: declarations[1], line: 2)
    }

    @Test(arguments: [EmitMode.kirDump, .jvmJar])
    func nullableParameterMatchesOnlyAfterJVMErasure(emit: EmitMode) throws {
        let factory = "fun Factory(value: Value?) = 1"
        let ctx = try compile(
            """
            class Value
            class Factory(val value: Value)
            \(factory)
            """,
            emit: emit,
            expecting: emit.isJVM ? [.error(code, containing: message)] : []
        )
        if emit.isJVM {
            try expectConflictRange(ctx, declaration: factory, line: 3)
        }
    }

    @Test
    func receiversAndContextParametersDoNotCreateErasureConflicts() throws {
        _ = try compile(
            """
            class Scope
            class ExtensionFactory(val value: Scope)
            fun Scope.ExtensionFactory() = 1
            class ContextFactory(val value: Scope)
            @OptIn(kotlin.ExperimentalContextParameters::class)
            context(scope: Scope)
            fun ContextFactory() = 1
            """,
            emit: .jvmJar
        )
    }

    private func compile(
        _ source: String,
        emit: EmitMode,
        expecting diagnostics: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        if !emit.isJVM {
            return try semaContext(from: source, expecting: diagnostics, includeStdlib: false)
        }
        let ctx = makeContextFromSource(source, emit: emit, includeStdlib: false)
        try runSema(ctx)
        assertExpectedDiagnostics(diagnostics, in: ctx)
        return ctx
    }

    private func expectConflictRange(
        _ ctx: CompilationContext,
        declaration: String,
        line: Int
    ) throws {
        let diagnostic = try #require(ctx.errorDiagnostics.first)
        let range = try #require(diagnostic.primaryRange)
        #expect(diagnostic.message == message)
        #expect(ctx.sourceManager.lineColumn(of: range.start) == LineColumn(line: line, column: 1))
        #expect(ctx.sourceManager.slice(range) == declaration)
    }
}

#if canImport(Testing)
@Suite
struct CallableConflictResolutionTests {
    @Test func namedLocalFunctionsRequireDistinctValueParameterNames() throws {
        let source = """
        fun bad(): Int {
            fun repeated(x: Int, x: Int): Int = x
            return 1
        }
        fun badPairs(): Int {
            fun duplicate(a: Int, b: Int, a: Int, b: Int): Int = a
            return 1
        }
        fun escaped(): Int {
            fun duplicate(`_`: Int, `_`: Int): Int = 1
            return 1
        }
        fun different(x: Int): Int {
            fun local(x: Int, y: Int): Int = x + y
            return local(x, 1)
        }
        fun separate(): Int {
            fun first(x: Int): Int = x
            fun second(x: Int): Int = x
            return first(1) + second(2)
        }
        @Suppress("REDECLARATION")
        fun quiet(): Int {
            fun repeated(x: Int, x: Int): Int = x
            return 1
        }
        val anonymousIgnored = fun(_: Int, _: Int): Int = 1
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-TYPE-0002", severity: .error)
        let ranges = Set(diagnostics.compactMap(\.primaryRange))
        #expect(ranges.count == 3)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-TYPE-0002" })
    }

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

    @Test(arguments: [false, true])
    func jvmImportedStubsCanDifferOnlyByReturnType(imported: Bool) throws {
        let path = imported ? "RenamedImportedCallable.kt" : "<kswiftk-jvm-import>/callable-conflict.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .jvmJar, includeStdlib: false)
        let source = """
        class Owner {
            fun answer(): Int = 42
            fun answer(): String = "42"
        }
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: .user,
                                      jvmProvenance: imported ? .importedClassfile : nil)
        try runSema(ctx)
        assertExpectedDiagnostics(imported ? [] : [Self.jvmConflict], in: ctx)
        guard imported else { return }
        let symbols = try #require(ctx.sema?.symbols)
        let name = ["Owner", "answer"].map(ctx.interner.intern)
        #expect(symbols.lookupAll(fqName: name).count == 2)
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

@Suite
struct LocalRedeclarationTests {
    @Test
    func sameScopeLocalValuesAndClassifiersCannotRedeclareNames() throws {
        let source = """
        fun duplicateVals() {
            val x = 1
            val x = 2
        }
        fun duplicateValAndVar() {
            val x = 1
            var x = 2
        }
        fun duplicateVarAndVal() {
            var x = 1
            val x = 2
        }
        fun duplicateValueAndClass() {
            val Local = 1
            class Local
        }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)

        let conflicts = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0001" && $0.message.contains("Conflicting local declarations")
        }
        #expect(conflicts.count == 4, "Expected one diagnostic for each redeclaration, got \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nestedShadowingAndLocalFunctionNameSharingRemainValid() throws {
        let source = """
        fun main() {
            val x = 1
            if (true) {
                val x = 2
            }
            fun x() = 2
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func separateTopLevelAccessorBodiesHaveIndependentLocalScopes() throws {
        let source = """
        val first: Int
            get() {
                val value = 1
                return value
            }
        val second: Int
            get() {
                val value = 2
                return value
            }
        """

        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
