@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct DeprecatedTempDirectorySourceOwnershipTests {
    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI, .wasmJS])
    func userTemporaryPathFunctionsRemainOrdinaryDeclarations(target: TargetTriple) throws {
        let ctx = context("""
        package kotlin.io
        fun createTempDir(): Int = 42
        fun createTempFile(): String = "local"
        fun directory(): Int = createTempDir()
        fun file(): String = createTempFile()
        """, profile: .full, target: target, library: nil)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        for (name, caller) in [("createTempDir", "directory"), ("createTempFile", "file")] {
            let fqName = ["kotlin", "io", name].map(ctx.interner.intern)
            let overloads = sema.symbols.lookupAll(fqName: fqName)
            try #require(overloads.count == 1)
            let symbol = try #require(overloads.first)
            #expect(!sema.symbols.isSyntheticStubSymbol(symbol))
            #expect(sema.symbols.externalLinkName(for: symbol) == nil)
            let function = try findKIRFunction(named: caller, in: kir, interner: ctx.interner)
            #expect(function.body.contains { instruction in
                guard case let .call(target, _, _, _, _, _, _, _) = instruction else { return false }
                return target == symbol
            })
        }
    }

    @Test
    func jvmTemporaryDirectoryKeepsExistingDeprecationRows() throws {
        let name = "createTempDir"
        let source = """
        import kotlin.io.createTempDir
        fun probe() = createTempDir()
        """
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "io", name].map(ctx.interner.intern)
        try assertSyntheticTempRegistration(sema: sema, fqName: fqName, interner: ctx.interner)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-DEPRECATED" && $0.severity == .error
        })
    }

    @Test(arguments: StdlibProfile.allCases)
    func bundledDirectoryOverloadsPreserveBootstrapAndDeprecation(profile: StdlibProfile) throws {
        let source = """
        import java.io.File
        import kotlin.io.createTempDir

        fun defaults(): File = createTempDir()
        fun prefixOnly(): File = createTempDir(prefix = "sample")
        fun withSuffix(): File = createTempDir(prefix = "sample", suffix = null)
        fun withDirectory(home: File): File = createTempDir(prefix = "sample", suffix = null, directory = home)
        """
        let libraryPath = "__bundled_native/TempDirectory.kt"
        let library = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == libraryPath
        })
        let wasmSources = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasmSources.contains { $0.path.hasSuffix("/TempDirectory.kt") })
        let expected = [
            "__kk_io_createTempDir_default:0:true",
            "__kk_io_createTempDir_prefix:1:true",
            "__kk_io_createTempDir_prefix_suffix:2:true",
            "__kk_io_createTempDir:3:true",
        ]
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false), (.wasmJS, false)] {
            let ctx = context(
                "@file:Suppress(\"DEPRECATION_ERROR\")\n" + source,
                profile: profile,
                target: target,
                library: bundled ? library : nil
            )
            if !bundled {
                try runSema(ctx)
                #expect(ctx.diagnostics.hasError)
                let sema = try #require(ctx.sema)
                let fqName = ["kotlin", "io", "createTempDir"].map(ctx.interner.intern)
                #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
                #expect(ctx.diagnostics.diagnostics.contains {
                    $0.severity == .error && $0.message.contains("createTempDir")
                        && $0.message.localizedCaseInsensitiveContains("unresolved")
                })
                #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
                if target.isWasm {
                    let unsuppressed = context(source, profile: profile, target: target, library: nil)
                    try runSema(unsuppressed)
                    #expect(unsuppressed.diagnostics.hasError)
                    #expect(!unsuppressed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
                }
                continue
            }
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let fqName = ["kotlin", "io", "createTempDir"].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: fqName).count == expected.count)
            for overload in sema.symbols.lookupAll(fqName: fqName) {
                let annotations = sema.symbols.annotations(for: overload)
                #expect(annotations.contains { annotation in
                    KnownCompilerAnnotation.deprecated.matches(annotation.annotationFQName) &&
                        annotation.arguments.contains { $0.contains("kotlin.io.path.createTempDirectory(prefix)") }
                }, "\(annotations)")
            }
            var calls: [String] = []
            for declaration in kir.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = instruction else { continue }
                    let label = ctx.interner.resolve(name)
                    guard label.hasPrefix("__kk_io_createTempDir") else { continue }
                    calls.append("\(label):\(arguments.count):\(canThrow)")
                    let declaredAt = symbol.flatMap { sema.symbols.symbol($0)?.declSite }
                    let originatesFromStdlib = declaredAt.flatMap { ctx.sourceManager.origin(of: $0.start.file) } == .bundledStdlib
                    #expect(originatesFromStdlib == bundled)
                }
            }
            #expect(calls.sorted() == expected.sorted())

            let deprecated = context(source, profile: profile, target: target, library: bundled ? library : nil)
            try runSema(deprecated)
            let errors = deprecated.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.count == expected.count)
            #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
        }
    }

    private func context(
        _ source: String,
        profile: StdlibProfile,
        target: TargetTriple,
        library: (path: String, contents: Data)?
    ) -> CompilationContext {
        let userPath = "temp-directory-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: userPath, contents: Data(source.utf8))
        if let library {
            _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
        }
        return CompilationContext(
            options: CompilerOptions(
                moduleName: "DeprecatedTempDirectorySourceOwnership",
                inputs: [userPath],
                outputPath: "unused.kir",
                emit: .kirDump,
                target: target,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false,
                stdlibProfile: profile
            ),
            sourceManager: manager,
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
    }
}

@Suite
struct DeprecatedTempFileSourceOwnershipTests {
    @Test
    func jvmFileUsesOrdinaryDefaultsAndRetainsErrorDeprecation() throws {
        let source = """
        import kotlin.io.createTempFile
        import java.io.File
        fun zero(): File = createTempFile()
        fun prefix(): File = createTempFile(prefix = "sample")
        fun suffix(): File = createTempFile(suffix = ".txt")
        fun directory(root: File): File = createTempFile(directory = root)
        fun all(root: File): File = createTempFile(directory = root, suffix = null, prefix = "sample")
        """
        let ctx = makeContextFromSource(
            "@file:Suppress(\"DEPRECATION_ERROR\")\n" + source,
            emit: .jvmJar, includeStdlib: false
        )
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "io", "createTempFile"].map(ctx.interner.intern)
        let rows = sema.symbols.lookupAll(fqName: fqName)
        try #require(rows.count == 1)
        let member = try #require(rows.first)
        let info = try #require(sema.symbols.symbol(member))
        #expect(!info.flags.contains(.synthetic))
        #expect(sema.symbols.externalLinkName(for: member) == nil)
        #expect(info.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == "<kswiftk-jvm>/files.kt")
        let signature = try #require(sema.symbols.functionSignature(for: member))
        #expect(signature.parameterTypes.count == 3)
        #expect(signature.valueParameterHasDefaultValues == [true, true, true])
        let names = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
        #expect(names == ["prefix", "suffix", "directory"])
        #expect(signature.parameterTypes == [sema.types.stringType, sema.types.makeNullable(sema.types.stringType),
                                             sema.types.makeNullable(signature.returnType)])
        let ast = try #require(ctx.ast)
        let userPath = try #require(ctx.options.inputs.first)
        let requests = allExprIDs(in: ast, path: userPath, ctx: ctx) { _, expression in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
            return ctx.interner.resolve(name) == "createTempFile"
        }
        #expect(requests.count == 5)
        #expect(requests.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == member })
        let deprecated = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try JVMPreparationPhase().run(deprecated)
        try runSema(deprecated)
        let errors = deprecated.errorDiagnostics
        #expect(errors.count == 5)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-DEPRECATED" && $0.message.contains("createTempFile") })
    }

    @Test(arguments: StdlibProfile.allCases)
    func bundledFileOverloadsPreserveBootstrapAndDeprecation(profile: StdlibProfile) throws {
        let source = """
        import java.io.File
        import kotlin.io.createTempFile

        fun defaults(): File = createTempFile()
        fun prefixOnly(): File = createTempFile(prefix = "sample")
        fun withSuffix(): File = createTempFile(prefix = "sample", suffix = null)
        fun withDirectory(home: File): File = createTempFile(directory = home, suffix = null, prefix = "sample")
        """
        let libraryPath = "__bundled_native/TempFile.kt"
        let library = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == libraryPath
        })
        let wasmSources = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasmSources.contains { $0.path.hasSuffix("/TempFile.kt") })
        let expected = [
            "__kk_io_createTempFile_default:0:true",
            "__kk_io_createTempFile_prefix:1:true",
            "__kk_io_createTempFile_prefix_suffix:2:true",
            "__kk_io_createTempFile:3:true",
        ]
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false), (.wasmJS, false)] {
            let ctx = context(
                "@file:Suppress(\"DEPRECATION_ERROR\")\n" + source,
                profile: profile,
                target: target,
                library: bundled ? library : nil
            )
            if !bundled {
                try runSema(ctx)
                #expect(ctx.diagnostics.hasError)
                let sema = try #require(ctx.sema)
                let fqName = ["kotlin", "io", "createTempFile"].map(ctx.interner.intern)
                #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
                #expect(ctx.diagnostics.diagnostics.contains {
                    $0.severity == .error && $0.message.contains("createTempFile")
                        && $0.message.localizedCaseInsensitiveContains("unresolved")
                })
                #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
                if target.isWasm {
                    let unsuppressed = context(source, profile: profile, target: target, library: nil)
                    try runSema(unsuppressed)
                    #expect(unsuppressed.diagnostics.hasError)
                    #expect(!unsuppressed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
                }
                continue
            }
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let fqName = ["kotlin", "io", "createTempFile"].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: fqName).count == expected.count)
            for overload in sema.symbols.lookupAll(fqName: fqName) {
                let annotations = sema.symbols.annotations(for: overload)
                #expect(annotations.contains { annotation in
                    KnownCompilerAnnotation.deprecated.matches(annotation.annotationFQName) &&
                        annotation.arguments.contains { $0.contains("kotlin.io.path.createTempFile(prefix, suffix)") }
                }, "\(annotations)")
            }
            var calls: [String] = []
            for declaration in kir.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = instruction else { continue }
                    let label = ctx.interner.resolve(name)
                    guard label.hasPrefix("__kk_io_createTempFile") else { continue }
                    calls.append("\(label):\(arguments.count):\(canThrow)")
                    let declaredAt = symbol.flatMap { sema.symbols.symbol($0)?.declSite }
                    let originatesFromStdlib = declaredAt.flatMap { ctx.sourceManager.origin(of: $0.start.file) } == .bundledStdlib
                    #expect(originatesFromStdlib == bundled)
                }
            }
            #expect(calls.sorted() == expected.sorted())

            let deprecated = context(source, profile: profile, target: target, library: bundled ? library : nil)
            try runSema(deprecated)
            let errors = deprecated.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.count == expected.count)
            #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
        }
    }

    private func context(
        _ source: String,
        profile: StdlibProfile,
        target: TargetTriple,
        library: (path: String, contents: Data)?
    ) -> CompilationContext {
        let userPath = "temp-directory-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: userPath, contents: Data(source.utf8))
        if let library {
            _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
        }
        return CompilationContext(
            options: CompilerOptions(
                moduleName: "DeprecatedTempFileSourceOwnership",
                inputs: [userPath],
                outputPath: "unused.kir",
                emit: .kirDump,
                target: target,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false,
                stdlibProfile: profile
            ),
            sourceManager: manager,
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
    }
}

/// Check the retained non-Native registration rows, not just their later runtime calls.
/// Both ownership fixtures already compile these contexts.
private func assertSyntheticTempRegistration(
    sema: SemaModule, fqName: [InternedString], interner: StringInterner
) throws {
    let overloads = sema.symbols.lookupAll(fqName: fqName).sorted { $0.rawValue < $1.rawValue }
    try #require(overloads.count == 4)
    let defaultSignature = try #require(sema.symbols.functionSignature(for: overloads[0]))
    let expectedParameters = [
        sema.types.stringType,
        sema.types.makeNullable(sema.types.stringType),
        sema.types.makeNullable(defaultSignature.returnType),
    ]
    let expectedNames = ["prefix", "suffix", "directory"]
    for (arity, symbol) in overloads.enumerated() {
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(signature.parameterTypes == Array(expectedParameters.prefix(arity)))
        #expect(signature.returnType == defaultSignature.returnType)
        let names = try signature.valueParameterSymbols.map { parameter in
            let info = try #require(sema.symbols.symbol(parameter))
            return interner.resolve(info.name)
        }
        #expect(names == Array(expectedNames.prefix(arity)))
        #expect(sema.symbols.annotations(for: symbol).contains {
            $0.annotationFQName == "kotlin.Deprecated" && $0.arguments.contains("level = DeprecationLevel.ERROR")
        })
    }
}
