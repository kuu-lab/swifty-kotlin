#if canImport(Testing)
import Foundation
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite
struct StdlibProfileTests {
    @Test
    func excludedPrefixesMatchWholePackageSegmentsOnly() {
        #expect(StdlibProfile.isExcludedFromMinimal(package: "kotlinx.coroutines"))
        #expect(StdlibProfile.isExcludedFromMinimal(package: "kotlinx.coroutines.flow"))
        #expect(StdlibProfile.isExcludedFromMinimal(package: "kotlin.io.path"))
        #expect(StdlibProfile.isExcludedFromMinimal(package: "kotlin.test.assertions"))
        // A sibling that merely shares a string prefix is not excluded.
        #expect(!StdlibProfile.isExcludedFromMinimal(package: "kotlin.testing"))
        #expect(!StdlibProfile.isExcludedFromMinimal(package: "kotlin.io"))
        // Kept because bundled `kotlin.io` / collection sources depend on it.
        #expect(!StdlibProfile.isExcludedFromMinimal(package: "kotlinx.io"))
        #expect(!StdlibProfile.isExcludedFromMinimal(package: "kotlin.concurrent"))
        #expect(!StdlibProfile.isExcludedFromMinimal(package: "kotlinx"))
        #expect(!StdlibProfile.isExcludedFromMinimal(package: "kotlin.collections"))
        #expect(!StdlibProfile.isExcludedFromMinimal(package: ""))
    }

    @Test
    func minimalPackageDecisionsMatchLegacyOracleForBundledPackages() throws {
        let sources = try BundledStdlib.collectBundledStdlibSources(profile: .full)
        var packages = Set(sources.map { StdlibProfile.declaredPackage(in: $0.contents) })
        packages.insert("kotlin.test")
        packages.insert("kotlin.testing")
        packages.insert("kotlinx.atomicfu")
        packages.insert("kotlinx.atomicfu.locks")

        for package in packages.sorted() {
            #expect(
                StdlibProfile.isExcludedFromMinimal(package: package) == legacyIsExcludedFromMinimal(package: package),
                "\(package)"
            )
            #expect(StdlibProfile.full.includes(package: package))
        }
    }

    private func legacyIsExcludedFromMinimal(package: String) -> Bool {
        if StdlibProfile.minimalExcludedExactPackages.contains(package) {
            return true
        }
        for prefix in StdlibProfile.minimalExcludedPackagePrefixes
            where package == prefix || package.hasPrefix(prefix + ".")
        {
            return true
        }
        return false
    }

    private func legacyDeclaredPackage(in contents: Data) -> String {
        guard let text = String(data: contents, encoding: .utf8) else { return "" }
        for line in text.split(separator: "\n") where line.hasPrefix("package ") {
            return line.dropFirst("package ".count)
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: ";"))
        }
        return ""
    }

    @Test
    func declaredPackageReadsFirstPackageLine() {
        let source = "// header\n/* block */\npackage kotlin.text\n\nfun f() {}\n"
        #expect(StdlibProfile.declaredPackage(in: Data(source.utf8)) == "kotlin.text")
        #expect(StdlibProfile.declaredPackage(in: Data("fun f() {}".utf8)).isEmpty)
    }

    @Test
    func profileSelectsFilesUsingLegacyPackageLineRules() throws {
        let cases: [(name: String, bytes: Data, package: String, keepInMinimal: Bool)] = [
            ("trim", Data("package \t\u{200B};;kotlin.test.assertions;;\u{3000}\n".utf8), "kotlin.test.assertions", false),
            ("sibling", Data("package kotlin.testing\n".utf8), "kotlin.testing", true),
            ("exact", Data("package kotlinx.atomicfu\n".utf8), "kotlinx.atomicfu", false),
            ("exactChild", Data("package kotlinx.atomicfu.locks\n".utf8), "kotlinx.atomicfu.locks", true),
            ("semicolon", Data("package ; kotlin.test ;\n".utf8), " kotlin.test ", true),
            ("crlfAfterHeader", Data("// header\r\npackage kotlin.test\r\n".utf8), "", true),
            ("crlfInPackage", Data("package kotlin.test\r\nfun f() {}\n".utf8), "kotlin.test\r\nfun f() {}", true),
            ("bom", Data("\u{FEFF}package kotlin.test\n".utf8), "kotlin.test", false),
            ("embeddedBOM", Data("package \u{FEFF}kotlin.test\n".utf8), "\u{FEFF}kotlin.test", true),
            ("invalidUTF8", Data("package kotlin.test\n".utf8) + Data([0xFF]), "", true),
            ("firstEmpty", Data("package ;;;\npackage kotlin.test\n".utf8), "", true),
            ("grapheme", Data("package \u{0301}p\n package ignored\npackage kotlin.test\n".utf8), "kotlin.test", false),
        ]
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("KSwiftKProfile-\(UUID().uuidString)", isDirectory: true)
        let stdlib = root.appendingPathComponent("Stdlib", isDirectory: true)
        try FileManager.default.createDirectory(at: stdlib, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for entry in cases {
            try entry.bytes.write(to: stdlib.appendingPathComponent(entry.name + ".kt"))
            #expect(StdlibProfile.declaredPackage(in: entry.bytes) == entry.package, "\(entry.name)")
            #expect(legacyDeclaredPackage(in: entry.bytes) == entry.package, "\(entry.name)")
        }

        let full = try BundledStdlib.collectBundledStdlibSources(resourcePath: root.path, profile: .full)
        let minimal = try BundledStdlib.collectBundledStdlibSources(resourcePath: root.path, profile: .minimal)
        #expect(full.map(\.path) == cases.map { "__bundled_\($0.name).kt" }.sorted())
        #expect(minimal.map(\.path) == cases.filter(\.keepInMinimal).map { "__bundled_\($0.name).kt" }.sorted())
    }

    @Test
    func minimalSourcesAreStrictSubsetOfFull() throws {
        let full = try BundledStdlib.collectBundledStdlibSources(profile: .full)
        let minimal = try BundledStdlib.collectBundledStdlibSources(profile: .minimal)
        #expect(!minimal.isEmpty)
        #expect(minimal.count < full.count)
        let expected = full.filter {
            !legacyIsExcludedFromMinimal(package: legacyDeclaredPackage(in: $0.contents))
        }
        #expect(minimal.map(\.path) == expected.map(\.path))
        #expect(minimal.contains { $0.path == "__bundled_kotlin/Pair/Pair.kt" })
        for source in minimal {
            let package = StdlibProfile.declaredPackage(in: source.contents)
            #expect(!StdlibProfile.isExcludedFromMinimal(package: package), "\(source.path) -> \(package)")
        }
        for source in full {
            #expect(
                StdlibProfile.declaredPackage(in: source.contents) == legacyDeclaredPackage(in: source.contents),
                "\(source.path)"
            )
        }
        // Order stays deterministic (fileID order is a golden-stability invariant).
        #expect(minimal.map(\.path) == minimal.map(\.path).sorted())
    }

    @Test
    func minimalSourcesKeepTransitiveSupportPackages() throws {
        let sources = try BundledStdlib.collectBundledStdlibSources(profile: .minimal)
        let packages = Set(sources.map { StdlibProfile.declaredPackage(in: $0.contents) })

        // java.nio.file.Path, java.util.UUID, and java.util.concurrent are
        // retained sources, so their support packages must remain in the artifact.
        #expect(packages.contains("java.net"))
        #expect(packages.contains("kotlin.uuid"))
        #expect(packages.contains("kotlinx.atomicfu.locks"))
        #expect(!packages.contains("kotlinx.atomicfu"))
    }

    @Test
    func profilesHaveDistinctManifestHashes() {
        #expect(BundledStdlib.manifestHash(profile: .full) != BundledStdlib.manifestHash(profile: .minimal))
        #expect(BundledStdlib.manifestHash() == BundledStdlib.manifestHash(profile: .full))
    }

    @Test
    func excludedPackagesListsWhatMinimalDrops() {
        #expect(BundledStdlib.excludedPackages(for: .full).isEmpty)
        let excluded = BundledStdlib.excludedPackages(for: .minimal)
        #expect(excluded.contains("kotlinx.coroutines"))
        #expect(!excluded.contains("kotlin.collections"))
    }

    @Test
    func injectionHonorsProfile() throws {
        let options = CompilerOptions(
            moduleName: "ProfileInjection",
            inputs: [],
            outputPath: NSTemporaryDirectory() + "profile-injection",
            emit: .library,
            target: CompilerTestSupport.defaultTargetTriple(),
            stdlibOnly: true,
            allowDefaultStdlibLibrary: false,
            stdlibProfile: .minimal
        )
        let ctx = CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try LoadSourcesPhase().run(ctx)
        let paths = ctx.sourceManager.fileIDs().map { ctx.sourceManager.path(of: $0) }
        #expect(paths.contains("__bundled_kotlin/Pair/Pair.kt"))
        #expect(!paths.contains { $0.hasPrefix("__bundled_kotlinx/coroutines/") })
        #expect(paths.contains { $0.hasPrefix("__bundled_kotlinx/io/") })
    }
}

@Suite
struct BundledStdlibDiagnosticsTests {
    /// Bundled stdlib sources must not produce any diagnostics, including warnings.
    /// A minimal user file is required because LoadSourcesPhase rejects empty inputs.
    @Test
    func testBundledStdlibEmitsZeroDiagnostics() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)

            let bundledDiagnostics = ctx.diagnostics.diagnostics.filter { diagnostic in
                guard let range = diagnostic.primaryRange else { return false }
                return !isUserSourceRange(range, in: ctx)
            }

            let bundledErrors = bundledDiagnostics.filter { $0.severity == .error }
            let bundledWarnings = bundledDiagnostics.filter { $0.severity == .warning }
            let bundledNotes = bundledDiagnostics.filter { $0.severity == .note }
            let bundledInfo = bundledDiagnostics.filter { $0.severity == .info }

            #expect(
                bundledErrors.isEmpty,
                "Bundled stdlib produced errors: \(bundledErrors)"
            )
            #expect(
                bundledWarnings.isEmpty,
                "Bundled stdlib produced warnings: \(bundledWarnings)"
            )
            #expect(
                bundledNotes.isEmpty,
                "Bundled stdlib produced notes: \(bundledNotes)"
            )
            #expect(
                bundledInfo.isEmpty,
                "Bundled stdlib produced info diagnostics: \(bundledInfo)"
            )
        }
    }

    /// A minimal user file still typechecks bundled Result sources but must not expose their unchecked-cast warnings.
    @Test
    func testBundledResultUncheckedCastWarningsDoNotHideUserWarnings() throws {
        let source = """
        fun cast(value: Any): List<Int> = value as List<Int>
        fun main() {}
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-UNCHECKED-CAST", atLeast: true)], includeStdlib: true, checkBundledBodies: true)

        let uncheckedCastWarnings = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-UNCHECKED-CAST" && $0.severity == .warning
        }
        let userWarnings = uncheckedCastWarnings.filter { diagnostic in
            guard let range = diagnostic.primaryRange else { return false }
            return isUserSourceRange(range, in: ctx)
        }
        let bundledWarnings = uncheckedCastWarnings.filter { diagnostic in
            guard let range = diagnostic.primaryRange else { return false }
            return !isUserSourceRange(range, in: ctx)
        }

        #expect(userWarnings.count == 1, "Expected the user cast warning to remain visible: \(uncheckedCastWarnings)")
        #expect(bundledWarnings.isEmpty, "Bundled Result cast warnings leaked: \(bundledWarnings)")
    }

    @Test
    func testStdlibSuppressionsDoNotHideUserWarnings() throws {
        let source = """
        import kotlinx.coroutines.test.StandardTestDispatcher

        fun unchecked(value: Any): List<String> = value as List<String>
        fun experimental() { StandardTestDispatcher() }
        fun unreachable(): Int {
            return 1
            return 2
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "Unexpected errors: \(ctx.diagnostics.diagnostics)")
            let userWarnings = ctx.diagnostics.diagnostics.filter { diagnostic in
                guard let range = diagnostic.primaryRange else { return false }
                return diagnostic.severity == .warning && isUserSourceRange(range, in: ctx)
            }
            #expect(userWarnings.map(\.code).sorted() == [
                "KSWIFTK-SEMA-0096",
                "KSWIFTK-SEMA-OPT-IN",
                "KSWIFTK-SEMA-UNCHECKED-CAST"
            ])
            let bundledDiagnostics = ctx.diagnostics.diagnostics.filter { diagnostic in
                guard let range = diagnostic.primaryRange else { return false }
                return !isUserSourceRange(range, in: ctx)
            }
            #expect(bundledDiagnostics.isEmpty, "Unexpected stdlib diagnostics: \(bundledDiagnostics)")
        }
    }

    /// Deprecated ERROR-level compatibility stubs in the bundled
    /// kotlinx.coroutines.flow sources must reject call sites with
    /// KSWIFTK-SEMA-DEPRECATED, matching kotlinc's behavior for the same APIs.
    @Test
    func testDeprecatedFlowStubsEmitErrorDiagnostics() throws {
        let source = """
        import kotlinx.coroutines.flow.*

        fun main() = kotlinx.coroutines.runBlocking {
            val outer = flowOf(flowOf(1))
            outer.merge()
            outer.flatten()
            flowOf(1, 2, 3).scanReduce { a, b -> a + b }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-DEPRECATED", atLeast: true)], includeStdlib: true)

        let deprecatedErrors = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-DEPRECATED" && $0.severity == .error
        }
        #expect(
            deprecatedErrors.count == 3,
            "Expected 3 deprecation errors for merge/flatten/scanReduce stubs: \(ctx.diagnostics.diagnostics)"
        )
    }

    /// KUU-3374: bundled String case-conversion deprecations stay warnings at API 2.4.
    @Test
    func testDeprecatedStringCaseConversionsEmitWarningsWithoutErrors() throws {
        let source = """
        fun main() {
            println("Abc".decapitalize())
            println("aBc".capitalize())
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-DEPRECATED", atLeast: true)], includeStdlib: true)

        let deprecations = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-DEPRECATED"
        }
        #expect(
            deprecations.count == 2,
            "Expected both deprecated APIs to warn: \(ctx.diagnostics.diagnostics)"
        )
        #expect(
            deprecations.allSatisfy { $0.severity == .warning },
            "Expected warnings, got: \(deprecations)"
        )
        #expect(
            !ctx.diagnostics.hasError,
            "Deprecation warnings must not fail compilation: \(ctx.diagnostics.diagnostics)"
        )
    }

    /// KUU-3763: upstream deprecates Float/Double/Byte/Short.toChar() at error
    /// level since Kotlin 2.3 (warning since 1.5). The bundled decls must emit
    /// KSWIFTK-SEMA-DEPRECATED errors like kotlinc; Int/Char receivers and the
    /// `toInt().toChar()` idiom stay clean.
    @Test
    func testDeprecatedPrimitiveToCharEmitErrorDiagnostics() throws {
        let source = """
        const val constDouble = 1.9.toChar()
        const val constByte = 65.toByte().toChar()

        fun main() {
            println(1.9.toChar())
            println(1.9f.toChar())
            println(65.toByte().toChar())
            println(65.toShort().toChar())
            println(65.toChar())
            println('a'.toChar())
            println(65.toByte().toInt().toChar())
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-DEPRECATED", atLeast: true)], includeStdlib: true)

        let deprecations = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-DEPRECATED"
        }
        #expect(
            deprecations.count == 6,
            "Expected deprecation errors for Double/Float/Byte/Short.toChar(): \(ctx.diagnostics.diagnostics)"
        )
        #expect(
            deprecations.allSatisfy { $0.severity == .error },
            "Expected error severity, got: \(deprecations)"
        )
    }

    /// KUU-1393: `scanReduce` is not a Kotlin stdlib API — it was renamed to
    /// `runningReduce` in Kotlin 1.5 and does not exist on any receiver in
    /// Kotlin 2.3.10. Every receiver must reject it as unresolved, matching
    /// kotlinc's `unresolved reference 'scanReduce'`.
    @Test
    func testScanReduceRejectedOnAllReceivers() throws {
        let receivers: [(label: String, call: String)] = [
            ("List", "listOf(1, 2).scanReduce { a, b -> a + b }"),
            ("MutableList", "mutableListOf(1, 2).scanReduce { a, b -> a + b }"),
            ("Set", "setOf(1, 2).scanReduce { a, b -> a + b }"),
            ("Iterable", "xs.scanReduce { a, b -> a + b }"),
            ("Sequence", "sequenceOf(1, 2).scanReduce { a, b -> a + b }"),
            ("Array", "arrayOf(1, 2).scanReduce { a, b -> a + b }"),
            ("IntArray", "intArrayOf(1, 2).scanReduce { a, b -> a + b }"),
            ("CharArray", "charArrayOf('a', 'b').scanReduce { a, b -> a }"),
            ("CharSequence", "cs.scanReduce { a, b -> a }"),
            ("String", "\"ab\".scanReduce { a, b -> a }"),
        ]
        for (label, call) in receivers {
            let prelude = switch label {
            case "Iterable": "val xs: Iterable<Int> = listOf(1, 2)\n"
            case "CharSequence": "val cs: CharSequence = \"ab\"\n"
            default: ""
            }
            let source = """
            \(prelude)fun main() {
                println(\(call))
            }
            """
            let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
            #expect(
                ctx.diagnostics.hasError,
                "\(label).scanReduce must be unresolved like kotlinc: \(ctx.diagnostics.diagnostics.map(\.code))"
            )
        }
    }
}

@Suite
struct StdlibSourceInjectionGuardTests {
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] == "1"),
        arguments: [EmitMode.jvmJar, .jvmClass, .library]
    )
    func directSourceInjectionRejectsBeforeAddingSources(emit: EmitMode) throws {
        let options = CompilerOptions(moduleName: "GuardProbe", inputs: [],
            outputPath: "probe", emit: emit, target: .hostDefault(),
            includeStdlib: emit == .library, stdlibOnly: true, allowDefaultStdlibLibrary: false)
        let context = CompilationContext(options: options, sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        do {
            if emit == .library {
                try LoadSourcesPhase().injectBundledStdlib(into: context)
            } else {
                try JVMPreparationPhase().injectJVMStdlibSources(context)
            }
            Issue.record("Expected the no-stock guard to reject source injection")
        } catch CompilerPipelineError.loadError {
            // The expected failure is a load error with a specific diagnostic.
        }
        #expect(context.sourceManager.fileIDs().isEmpty)
        #expect(context.jvmStdlibProducerFacades.isEmpty)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SOURCE-0104"])
        #expect(errors.first?.message.contains("KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS=1") == true)
    }
}
#endif
