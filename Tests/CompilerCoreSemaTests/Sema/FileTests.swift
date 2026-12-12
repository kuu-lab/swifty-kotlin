#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

// MARK: - STDLIB-IO-PROP-003: File.invariantSeparatorsPath
//
// Sema-surface tests for the `kotlin.io.invariantSeparatorsPath` extension
// property on `java.io.File`.
//
// Kotlin signature:
//   public val File.invariantSeparatorsPath: String
//     get() = if (File.separatorChar != '/') path.replace(File.separatorChar, '/') else path

@Suite
struct FileInvariantSeparatorsPathTests {
    @Test func testFileInvariantSeparatorsPathResolvesInSource() throws {
        let source = """
        import java.io.File
        import kotlin.io.invariantSeparatorsPath

        fun normalized(file: File): String {
            return file.invariantSeparatorsPath
        }

        fun length(file: File): Int {
            val normalized: String = file.invariantSeparatorsPath
            return normalized.length
        }

        fun main() {
            val s: String = File("/tmp/foo").invariantSeparatorsPath
            println(s)
        }

        fun stub(file: File): String = file.invariantSeparatorsPath
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            #expect(
                !ctx.diagnostics.hasError,
                "File.invariantSeparatorsPath should resolve as String: \(ctx.diagnostics.diagnostics.map { $0.message })"
            )

            let interner = ctx.interner
            let sema = try #require(ctx.sema)
            let symbols = sema.symbols
            let types = sema.types

            let fileSymbol = try #require(
                symbols.lookup(fqName: ["java", "io", "File"].map(interner.intern))
            )
            let fileType = types.make(.classType(ClassType(
                classSymbol: fileSymbol, args: [], nullability: .nonNull
            )))

            let candidates = symbols.lookupAll(
                fqName: ["kotlin", "io", "invariantSeparatorsPath"].map(interner.intern)
            )
            let property = try #require(candidates.first { symbolID in
                guard symbols.symbol(symbolID)?.kind == .property else {
                    return false
                }
                return symbols.extensionPropertyReceiverType(for: symbolID) == fileType
            })

            #expect(symbols.propertyType(for: property) == types.stringType)
        }
    }
}

/// STDLIB-IO-PROP-004: Validates that the synthetic `kotlin.io.File.isRooted`
/// extension property is registered with the `java.io.File` receiver and is
/// resolvable in Sema with a `Boolean` result type. The runtime link is
/// `kk_file_isRooted` (see `Sources/Runtime/RuntimeFileIO.swift`).
@Suite
struct FileIsRootedTests {
    private static let fixture = SemaFixture(surface: "File.isRooted", includeStdlib: true)

    private func sharedSema(
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> (SemaModule, StringInterner) {
        try Self.fixture.shared(sourceLocation: sourceLocation)
    }

    private func makeSema(
        source: String = "fun noop() {}",
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> (SemaModule, StringInterner) {
        try Self.fixture.make(source: source, sourceLocation: sourceLocation)
    }

    /// The extension property symbol lives under `kotlin.io.isRooted` with
    /// `java.io.File` as its receiver type and `Boolean` as its return type.
    /// The accessor getter must share the same external link name so codegen
    /// can dispatch the property read through `kk_file_isRooted`.
    @Test func testFileIsRootedExtensionPropertyIsRegistered() throws {
        let (sema, interner) = try sharedSema()
        let kotlinIOPkg = ["kotlin", "io"].map { interner.intern($0) }
        let javaIOPkg = ["java", "io"].map { interner.intern($0) }
        let fileSymbol = try #require(sema.symbols.lookup(
            fqName: javaIOPkg + [interner.intern("File")]
        ))
        let fileType = sema.types.make(.classType(ClassType(
            classSymbol: fileSymbol,
            args: [],
            nullability: .nonNull
        )))
        let boolType = sema.types.make(.primitive(.boolean, .nonNull))

        let propertySymbol = try #require(
            sema.symbols.lookupAll(fqName: kotlinIOPkg + [interner.intern("isRooted")]).first { symbolID in
                sema.symbols.symbol(symbolID)?.kind == .property
                    && sema.symbols.extensionPropertyReceiverType(for: symbolID) == fileType
            },
            "Expected kotlin.io.File.isRooted extension property"
        )
        #expect(sema.symbols.propertyType(for: propertySymbol) == boolType)

        let getterSymbol = try #require(sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol))
        let signature = try #require(sema.symbols.functionSignature(for: getterSymbol))
        #expect(signature.receiverType == fileType)
        #expect(signature.returnType == boolType)
        #expect(signature.parameterTypes.isEmpty)
    }

    /// User code that reads `file.isRooted` should type-check without errors
    /// and the surrounding function should still infer `Boolean`. The branch
    /// usage mirrors typical stdlib call sites where `isRooted` gates further
    /// path manipulation.
    @Test func testFileIsRootedResolvesInSource() throws {
        let source = """
        import java.io.File

        fun checkRoot(file: File): Boolean {
            return file.isRooted
        }

        fun useInBranch(file: File): String {
            return if (file.isRooted) "abs" else "rel"
        }
        """

        let (sema, interner) = try makeSema(source: source)
        let checkRootSymbol = try #require(sema.symbols.lookup(fqName: [interner.intern("checkRoot")]))
        let checkSignature = try #require(sema.symbols.functionSignature(for: checkRootSymbol))
        #expect(
            checkSignature.returnType == sema.types.make(.primitive(.boolean, .nonNull)),
            "checkRoot should still return Boolean once isRooted resolves"
        )

        let useInBranchSymbol = try #require(
            sema.symbols.lookup(fqName: [interner.intern("useInBranch")])
        )
        let branchSignature = try #require(sema.symbols.functionSignature(for: useInBranchSymbol))
        #expect(
            branchSignature.returnType == sema.types.stringType,
            "useInBranch should still return String once isRooted resolves"
        )
    }
}

/// KSP-619: Validates that the `kotlin.io` filesystem exception hierarchy comes
/// from the bundled Kotlin source (`Stdlib/kotlin/io/FileSystemException.kt`)
/// rather than synthetic stubs: `FileSystemException` derives from
/// `kotlin.Exception`, the concrete exceptions derive from it, and every
/// constructor arity binds to its own runtime storage entry point.
@Suite
struct FileSystemExceptionStdlibTests {
    private static let fixture = SemaFixture(surface: "FileSystemException", diagnostics: .unchecked, includeStdlib: true)

    private func sharedSema(
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> (SemaModule, StringInterner) {
        try Self.fixture.shared(sourceLocation: sourceLocation)
    }

    private func makeSema(
        source: String = "fun noop() {}",
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> (SemaModule, StringInterner) {
        try Self.fixture.make(source: source, sourceLocation: sourceLocation)
    }

    private func classSymbol(
        _ fqName: [String],
        _ sema: SemaModule,
        _ interner: StringInterner
    ) throws -> SymbolID {
        let symbol = try #require(sema.symbols.lookup(fqName: fqName.map { interner.intern($0) }))
        #expect(sema.symbols.symbol(symbol)?.kind == .class)
        return symbol
    }

    private func expectConstructors(
        of exceptionSymbol: SymbolID,
        fqName: [String],
        bridges: [SemaRuntimeFunction],
        sema: SemaModule,
        interner: StringInterner
    ) throws {
        let fileSymbol = try classSymbol(["java", "io", "File"], sema, interner)
        let fileType = sema.types.make(.classType(ClassType(
            classSymbol: fileSymbol,
            args: [],
            nullability: .nonNull
        )))
        let nullableFileType = sema.types.make(.classType(ClassType(
            classSymbol: fileSymbol,
            args: [],
            nullability: .nullable
        )))
        let nullableStringType = sema.types.makeNullable(sema.types.stringType)
        let exceptionType = sema.types.make(.classType(ClassType(
            classSymbol: exceptionSymbol,
            args: [],
            nullability: .nonNull
        )))

        let constructorFQName = fqName.map { interner.intern($0) } + [interner.intern("<init>")]
        let constructors = sema.symbols.lookupAll(fqName: constructorFQName).filter {
            sema.symbols.symbol($0)?.kind == .constructor
        }
        let expectedParameterTypes: [[TypeID]] = [
            [fileType],
            [fileType, nullableFileType],
            [fileType, nullableFileType, nullableStringType],
        ]
        #expect(bridges.count == expectedParameterTypes.count)
        for (parameterTypes, bridge) in zip(expectedParameterTypes, bridges) {
            let linkName = runtimeABIName(bridge)
            let constructor = try #require(constructors.first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes == parameterTypes
            })
            #expect(sema.symbols.functionSignature(for: constructor)?.returnType == exceptionType)
            #expect(sema.symbols.externalLinkName(for: constructor) == linkName)
        }
    }

    @Test func testHierarchyIsSourceBacked() throws {
        let (sema, interner) = try sharedSema()

        let exceptionSymbol = try classSymbol(["kotlin", "Exception"], sema, interner)
        let fileSystemSymbol = try classSymbol(["kotlin", "io", "FileSystemException"], sema, interner)
        #expect(sema.symbols.directSupertypes(for: fileSystemSymbol).contains(exceptionSymbol))

        for name in ["FileAlreadyExistsException", "AccessDeniedException", "NoSuchFileException"] {
            let symbol = try classSymbol(["kotlin", "io", name], sema, interner)
            #expect(sema.symbols.directSupertypes(for: symbol).contains(fileSystemSymbol))
            #expect(!sema.symbols.directSupertypes(for: symbol).contains(exceptionSymbol))
        }
    }

    @Test func testConstructorsBindToRuntimeStorage() throws {
        let (sema, interner) = try sharedSema()

        let cases: [([String], [SemaRuntimeFunction])] = [
            (["kotlin", "io", "FileSystemException"], [.fileSystemExceptionNewFile, .fileSystemExceptionNewFileOther, .fileSystemExceptionNewFileOtherReason]),
            (["kotlin", "io", "FileAlreadyExistsException"], [.fileAlreadyExistsExceptionNewFile, .fileAlreadyExistsExceptionNewFileOther, .fileAlreadyExistsExceptionNewFileOtherReason]),
            (["kotlin", "io", "AccessDeniedException"], [.accessDeniedExceptionNewFile, .accessDeniedExceptionNewFileOther, .accessDeniedExceptionNewFileOtherReason]),
            (["kotlin", "io", "NoSuchFileException"], [.noSuchFileExceptionNewFile, .noSuchFileExceptionNewFileOther, .noSuchFileExceptionNewFileOtherReason]),
        ]
        for (fqName, bridges) in cases {
            let symbol = try classSymbol(fqName, sema, interner)
            try expectConstructors(
                of: symbol,
                fqName: fqName,
                bridges: bridges,
                sema: sema,
                interner: interner
            )
        }
    }

    @Test func testResolvesInSource() throws {
        _ = try makeSema(source: """
        import java.io.File
        import kotlin.io.AccessDeniedException
        import kotlin.io.FileAlreadyExistsException
        import kotlin.io.FileSystemException

        fun build(file: File): FileAlreadyExistsException = FileAlreadyExistsException(file)

        fun buildWithOther(file: File, other: File?): FileAlreadyExistsException =
            FileAlreadyExistsException(file, other)

        fun buildWithReason(file: File, other: File?, reason: String?): AccessDeniedException =
            AccessDeniedException(file, other, reason)

        fun properties(e: FileSystemException): String =
            "${e.file.path}|${e.other?.path}|${e.reason}"

        fun catchAsBase(file: File): String =
            try { throw AccessDeniedException(file) }
            catch (e: FileSystemException) { e.message ?: "caught" }
        """)
    }
}

@Suite
struct FilePrivateTopLevelPropertyTests {
    @Test(arguments: ["", "package demo\n"], ["private val", "private var", "private const val"])
    func propertiesBindToTheirOwnFile(package: String, declaration: String) throws {
        let expectedValues = ["f1", "f2-diff"]
        let sources = [
            "\(package)\(declaration) secret = \"\(expectedValues[0])\"\nfun useSecret(): String = secret",
            "\(package)\(declaration) secret = \"\(expectedValues[1])\"\nfun useLocal(): String = secret",
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let properties = sema.symbols.lookupByShortName(ctx.interner.intern("secret"))
                .filter { sema.symbols.symbol($0)?.kind == .property }
            #expect(properties.count == 2)
            #expect(Set(properties.compactMap { sema.symbols.sourceFileID(for: $0) }).count == 2)
            let references = sema.bindings.identifierSymbols.values.filter { properties.contains($0) }
            #expect(Set(references) == Set(properties))
            if declaration != "private var" {
                let constants = ConstantCollector().collectPropertyConstantInitializers(
                    ast: try #require(ctx.ast), sema: sema, interner: ctx.interner, sourceByFileID: [:]
                )
                for (path, expectedValue) in zip(paths, expectedValues) {
                    let fileID = try #require(ctx.sourceManager.fileID(forPath: path))
                    let property = try #require(properties.first { sema.symbols.sourceFileID(for: $0) == fileID })
                    #expect(constants[property] == .stringLiteral(ctx.interner.intern(expectedValue)))
                }
            }
        }
    }

    @Test(arguments: ["val", "internal val", "private val"])
    func declarationsInSameScopeStillConflict(declaration: String) throws {
        let sources = declaration == "private val"
            ? ["private val secret = 1\nprivate val secret = 2"]
            : ["\(declaration) secret = 1", "\(declaration) secret = 2"]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" })
        }
    }

    /// KUU-4312: an unqualified reference to a file-private top-level
    /// property from another file is unresolved (the declaration is not a
    /// candidate), while the qualified `demo.secret` spelling still reports
    /// the private-access error, matching kotlinc's "private in file".
    @Test(arguments: [
        ("secret", "KSWIFTK-SEMA-0022"),
        ("demo.secret", "KSWIFTK-SEMA-0040"),
    ])
    func anotherFileCannotAccessPrivateProperty(reference: String, expectedCode: String) throws {
        try withTemporaryFiles(contents: [
            "package demo\nprivate val secret = 1",
            "package demo\nfun use(): Int = \(reference)",
        ]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == expectedCode })
        }
    }

    /// KUU-4312: a file-private top-level declaration in another file of the
    /// same package is not a resolution candidate, so a wildcard-imported
    /// enum entry with the same name wins instead of the use site reporting
    /// SEMA-0040.
    @Test
    func filePrivateTopLevelDeclDoesNotShadowWildcardImportedEnumEntry() throws {
        let sources = [
            """
            package demo

            private val SUSPEND = "hidden"
            """,
            """
            package demo

            enum class BufferOverflow { SUSPEND, DROP_OLDEST, DROP_LATEST }
            """,
            """
            package demo
            import demo.BufferOverflow.*

            fun check(): BufferOverflow = SUSPEND
            fun checkOldest(): BufferOverflow = DROP_OLDEST
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let intern = ctx.interner.intern
            let entry = try #require(sema.symbols.lookup(fqName: [
                intern("demo"), intern("BufferOverflow"), intern("SUSPEND"),
            ]))
            let hidden = try #require(sema.symbols.lookup(fqName: [
                intern("demo"), intern("SUSPEND"),
            ]))
            let boundSymbols = Set(sema.bindings.identifierSymbols.values)
            #expect(boundSymbols.contains(entry))
            #expect(!boundSymbols.contains(hidden))
        }
    }

    @Test(arguments: [false, true])
    func privateAndPublicPropertiesStillConflict(reverse: Bool) throws {
        var sources = [
            "package demo\nval secret = 1\nfun publicUse(): Int = secret",
            "package demo\nprivate val secret = 2\nfun privateUse(): Int = secret",
            "package demo\nfun otherUse(): Int = secret",
        ]
        if reverse { sources.reverse() }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" })
        }
    }
}

// Found while investigating a `@file:Suppress("DEPRECATION_ERROR")` header
// that failed to suppress a deprecation diagnostic raised inside a trailing
// `fun main() { ... }` block body (PR #6562's KSP-1216 native concurrent
// top-level tests). File-level `@Suppress` registers the CST root node's
// range as its suppression window, and that range is the accumulation of
// every top-level declaration's range — see
// `DeclarationBoundaryTests.testRootRangeReachesTrailingBlockBodiedFunction`
// for the parser-level root cause and fix.
@Suite
struct FileSuppressAnnotationTests {
    @Test
    func fileSuppressReachesDiagnosticInsideTrailingBlockBodiedFunction() throws {
        let source = """
        @file:Suppress("DEPRECATION_ERROR")

        @Deprecated("old", level = DeprecationLevel.ERROR)
        fun oldFn(): Int = 1

        fun main() {
            println(oldFn())
        }
        """
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(context)
            let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.isEmpty, "Unexpected errors: \(errors.map { $0.code + ": " + $0.message })")
        }
    }
}
#endif
