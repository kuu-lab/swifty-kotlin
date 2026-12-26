#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct SignedRandomImportTests {
    @Test
    func acceptsExplicitAliasAndWildcardImports() throws {
        let library = try testStdlibArtifactPath()
        for imports in [
            "import kotlin.random.Random\nimport kotlin.random.nextInt\nimport kotlin.random.nextLong",
            "import kotlin.random.*",
            "import kotlin.random.Random\nimport kotlin.random.nextInt as intInRange\nimport kotlin.random.nextLong as longInRange",
        ] {
            let intName = imports.contains("as intInRange") ? "intInRange" : "nextInt"
            let longName = imports.contains("as longInRange") ? "longInRange" : "nextLong"
            let source = """
            \(imports)
            fun ranges(random: Random) {
                random.nextInt()
                random.nextInt(10)
                random.nextInt(1, 10)
                val a: Int = random.\(intName)(1..10)
                val b: Int = random.\(intName)(range = 1..10)
                val c: Int = Random.\(intName)(1..10)
                val d: Int = Random.Default.\(intName)(1..10)

                random.nextLong()
                random.nextLong(10L)
                random.nextLong(1L, 10L)
                val e: Long = random.\(longName)(1L..10L)
                val f: Long = random.\(longName)(range = 1L..10L)
                val g: Long = Random.\(longName)(1L..10L)
                val h: Long = Random.Default.\(longName)(1L..10L)
            }
            fun optional(random: Random?) {
                val a: Int? = random?.\(intName)(1..10)
                val b: Long? = random?.\(longName)(1L..10L)
            }
            fun main() {}
            """
            let ctx = try semaContext(from: source, includeStdlib: false, stdlibLibraryPath: library, allowDefaultStdlibLibrary: false)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func rejectsRangeCallsWithoutExtensionImports() throws {
        let library = try testStdlibArtifactPath()
        let sources = [
            """
            import kotlin.random.Random
            fun missingInt(random: Random) {
                random.nextInt(1..20)
                Random.nextInt(1..20)
            }
            """,
            """
            import kotlin.random.Random
            fun missingLong(random: Random) {
                random.nextLong(1L..20L)
                Random.nextLong(1L..20L)
            }
            """,
            """
            import kotlin.random.Random
            import kotlin.random.nextInt as intInRange
            import kotlin.random.nextLong as longInRange
            fun aliasDoesNotExposeOriginalNames(random: Random) {
                random.nextInt(1..20)
                random.nextLong(1L..20L)
            }
            """,
        ]
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let paths = try sources.enumerated().map { index, source -> String in
            let path = directory.appendingPathComponent("signed_random_scope_\(index).kt").path
            try source.write(toFile: path, atomically: true, encoding: .utf8)
            return path
        }

        let ctx = makeCompilationContext(
            inputs: paths, includeStdlib: false,
            stdlibLibraryPath: library, allowDefaultStdlibLibrary: false
        )
        do { try runSema(ctx) } catch { }
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        for path in paths {
            #expect(errors.contains { diagnostic in
                guard let file = diagnostic.primaryRange?.start.file else { return false }
                return ctx.sourceManager.path(of: file) == path
            }, "Expected rejection in \(path): \(errors)")
        }
        #expect(!errors.contains { $0.message.contains("Unresolved import") })
    }

    @Test
    func signedMembersRemainVisibleAndExtensionImportsStayFileScoped() throws {
        let library = try testStdlibArtifactPath()
        try withTemporaryFile(contents: """
        import kotlin.random.Random
        import kotlin.random.nextInt
        import kotlin.random.nextLong
        fun imported(random: Random) {
            random.nextInt(1..10)
            random.nextLong(1L..10L)
            Random.nextInt(1..10)
            Random.nextLong(1L..10L)
        }
        """) { importedPath in
            try withTemporaryFile(contents: """
            import kotlin.random.Random
            fun membersRemainVisible(random: Random) {
                random.nextInt()
                random.nextInt(10)
                random.nextInt(1, 10)
                Random.nextInt(1, 10)
                random.nextLong()
                random.nextLong(10L)
                random.nextLong(1L, 10L)
                Random.nextLong(1L, 10L)
            }
            fun missingExtensions(random: Random) {
                random.nextInt(1..10)
                random.nextLong(1L..10L)
            }
            """) { missingPath in
                let ctx = makeCompilationContext(
                    inputs: [importedPath, missingPath], includeStdlib: false,
                    stdlibLibraryPath: library, allowDefaultStdlibLibrary: false
                )
                do { try runSema(ctx) } catch { }
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(!errors.isEmpty, "The missing range imports should be rejected")
                #expect(errors.allSatisfy { diagnostic in
                    guard let file = diagnostic.primaryRange?.start.file else { return false }
                    return ctx.sourceManager.path(of: file) == missingPath
                }, "\(errors)")
            }
        }
    }
}
#endif

@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct UnsignedRandomImportTests {
    @Test
    func acceptsExplicitAliasAndWildcardImports() throws {
        let library = try testStdlibArtifactPath()
        for imports in [
            "import kotlin.random.Random\nimport kotlin.random.nextUInt\nimport kotlin.random.nextULong",
            "import kotlin.random.*",
            "import kotlin.random.Random\nimport kotlin.random.nextUInt as uintBits\nimport kotlin.random.nextULong as ulongBits",
        ] {
            let uintName = imports.contains("as uintBits") ? "uintBits" : "nextUInt"
            let ulongName = imports.contains("as ulongBits") ? "ulongBits" : "nextULong"
            let source = """
            \(imports)
            fun bits(random: Random) {
                val a: UInt = random.\(uintName)()
                val b: UInt = random.\(uintName)(until = 10u)
                val c: UInt = random.\(uintName)(from = 1u, until = 10u)
                val d: UInt = random.\(uintName)(range = 1u..10u)
                val e: ULong = random.\(ulongName)()
                val f: ULong = random.\(ulongName)(until = 10uL)
                val g: ULong = random.\(ulongName)(from = 1uL, until = 10uL)
                val h: ULong = random.\(ulongName)(range = 1uL..10uL)
                val i: UInt = Random.\(uintName)()
                val j: ULong = Random.\(ulongName)()
                val k: ULong = Random.Default.\(ulongName)()
            }
            fun optional(random: Random?) {
                val a: UInt? = random?.\(uintName)()
                val b: ULong? = random?.\(ulongName)()
            }
            fun main() {}
            """
            let ctx = try semaContext(from: source, includeStdlib: false, stdlibLibraryPath: library, allowDefaultStdlibLibrary: false)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            for name in ["nextUInt", "nextULong"] {
                let packagePath = ["kotlin", "random", name].map(ctx.interner.intern)
                #expect(sema.symbols.lookupAll(fqName: packagePath).count == 4)
                for owner in [["kotlin", "random", "Random"], ["kotlin", "random", "Random", "Default"]] {
                    #expect(sema.symbols.lookupAll(fqName: (owner + [name]).map(ctx.interner.intern)).isEmpty)
                }
            }
        }
    }

    @Test
    func preservesRejectionBoundaries() throws {
        let library = try testStdlibArtifactPath()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var paths: [String] = []
        for name in ["nextUInt", "nextULong"] {
            let cases = [
                "import kotlin.random.Random\nfun probe(random: Random) = random.\(name)()",
                "import kotlin.random.Random\nimport kotlin.random.\(name) as bits\nfun probe(random: Random) = random.\(name)()",
                "import kotlin.random.*\nfun probe(random: Random?) = random.\(name)()",
                "import kotlin.random.*\nfun probe(random: Random) = random.\(name)<Int>()",
                "import kotlin.random.*\nfun probe(random: Random) = random.\(name)(1..10)",
            ]
            for (index, source) in cases.enumerated() {
                let path = directory.appendingPathComponent("\(name)_\(index).kt").path
                let uniqueSource = source.replacingOccurrences(of: "fun probe(", with: "fun probe_\(name)_\(index)(")
                try uniqueSource.write(toFile: path, atomically: true, encoding: .utf8)
                paths.append(path)
            }
        }
        let ctx = makeCompilationContext(
            inputs: paths, includeStdlib: false,
            stdlibLibraryPath: library, allowDefaultStdlibLibrary: false
        )
        do { try runSema(ctx) } catch { }
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        for path in paths {
            #expect(errors.contains { diagnostic in
                guard let file = diagnostic.primaryRange?.start.file else { return false }
                return ctx.sourceManager.path(of: file) == path
            }, "Expected rejection in \(path): \(errors)")
        }
        #expect(!errors.contains { $0.message.contains("Unresolved import") })
    }

    @Test
    func importDoesNotLeakBetweenFilesAndSignedMembersRemainVisible() throws {
        let library = try testStdlibArtifactPath()
        try withTemporaryFile(contents: """
        import kotlin.random.Random
        import kotlin.random.nextULong
        fun imported(random: Random): ULong = random.nextULong()
        """) { importedPath in
            try withTemporaryFile(contents: """
            import kotlin.random.Random
            fun signed(random: Random) { val a: Int = random.nextInt(); val b: Long = random.nextLong() }
            fun missing(random: Random): ULong = random.nextULong()
            """) { otherPath in
                let ctx = makeCompilationContext(
                    inputs: [importedPath, otherPath], includeStdlib: false,
                    stdlibLibraryPath: library, allowDefaultStdlibLibrary: false
                )
                do { try runSema(ctx) } catch { }
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.count == 1, "\(errors)")
                #expect(errors.first?.message.contains("nextULong") == true)
            }
        }
    }
}
