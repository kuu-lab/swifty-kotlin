@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ScopedBundledStdlibFixtureTests {
    private static let variance = "kotlin/reflect/KVariance.kt"
    private static let annotations = "kotlin/internal/Annotations.kt"

    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI])
    func exactCatalogSelectionAndFileOrder(target: TargetTriple) throws {
        let paths = [Self.variance, Self.annotations]
        let user = "scoped-user.kt"
        for selection in [paths, paths.reversed().map { $0 }] {
            let context = try makeCompilationContext(
                inputs: [user], bundledStdlibFiles: selection, target: target
            )
            let manager = context.sourceManager
            let catalog = try BundledStdlib.collectBundledStdlibSources(forWasmTarget: target.isWasm)
            let expectedPaths = paths.sorted().map { "__bundled_\($0)" }
            #expect(manager.fileIDs().map { manager.path(of: $0) } == expectedPaths)
            for file in manager.fileIDs() {
                let actual = try #require(catalog.first { $0.path == manager.path(of: file) })
                #expect(manager.contents(of: file) == actual.contents)
                #expect(manager.origin(of: file) == .bundledStdlib)
            }
            #expect(!context.options.includeStdlib)
            #expect(context.options.stdlibLibraryPath == nil)
            #expect(!context.options.allowDefaultStdlibLibrary)
            #expect(context.stdlibSemaSnapshot == nil)
            _ = manager.addFile(path: user, contents: Data("fun sample() = 1".utf8))
            try runFrontend(context)
            #expect(!context.diagnostics.hasError)
            #expect(manager.fileIDs().map { manager.path(of: $0) } == expectedPaths + [user])
            let userID = try #require(manager.fileID(forPath: user))
            #expect(manager.origin(of: userID) == .user)
        }
    }

    @Test(arguments: ["/kotlin/reflect/KVariance.kt", "../KVariance.kt", "kotlin//KVariance.kt",
                      "kotlin/./KVariance.kt", "kotlin/../KVariance.kt", "kotlin\\KVariance.kt"])
    func rejectsNoncanonicalPaths(path: String) {
        #expect(throws: ScopedBundledStdlibError.invalidPath(path)) {
            try makeCompilationContext(inputs: ["user.kt"], bundledStdlibFiles: [path])
        }
    }

    @Test
    func rejectsMissingDuplicateAndCollidingPaths() {
        #expect(throws: ScopedBundledStdlibError.emptySelection) {
            try makeCompilationContext(inputs: ["user.kt"], bundledStdlibFiles: [])
        }
        #expect(throws: ScopedBundledStdlibError.missingPath("kotlin/MissingFixture.kt")) {
            try makeCompilationContext(inputs: ["user.kt"], bundledStdlibFiles: ["kotlin/MissingFixture.kt"])
        }
        #expect(throws: ScopedBundledStdlibError.duplicatePath(Self.variance)) {
            try makeCompilationContext(inputs: ["user.kt"], bundledStdlibFiles: [Self.variance, Self.variance])
        }
        let collision = "__bundled_\(Self.variance)"
        #expect(throws: ScopedBundledStdlibError.inputPathCollision(collision)) {
            try makeCompilationContext(inputs: [collision], bundledStdlibFiles: [Self.variance])
        }
    }

    @Test
    func rejectsFullSourceAndArtifactMixing() {
        #expect(throws: ScopedBundledStdlibError.mixedStdlibConfiguration) {
            try semaContext(from: "fun sample() = 1", includeStdlib: true, bundledStdlibFiles: [Self.variance])
        }
        #expect(throws: ScopedBundledStdlibError.mixedStdlibConfiguration) {
            try kirContext(from: "fun sample() = 1", bundledStdlibFiles: [Self.variance],
                           stdlibLibraryPath: "unused.kklib")
        }
        #expect(throws: ScopedBundledStdlibError.mixedStdlibConfiguration) {
            try semaContext(from: "fun sample() = 1", bundledStdlibFiles: [Self.variance],
                            allowDefaultStdlibLibrary: true)
        }
        #expect(throws: ScopedBundledStdlibError.mixedStdlibConfiguration) {
            try SemaFixture(surface: "invalid", includeStdlib: true, bundledStdlibFiles: [Self.variance]).shared()
        }
    }

    @Test
    func semaAndKIRWrappersUseAuthoredEnum() throws {
        let source = "fun read(): kotlin.reflect.KVariance = kotlin.reflect.KVariance.IN"
        let paths = [Self.variance]
        let contexts = [
            try semaContext(from: source, bundledStdlibFiles: paths),
            try kirContext(from: [source], bundledStdlibFiles: paths),
        ]
        for context in contexts {
            let sema = try #require(context.sema)
            let id = try #require(sema.symbols.lookup(fqName: ["kotlin", "reflect", "KVariance"].map(context.interner.intern)))
            let file = try #require(sema.symbols.sourceFileID(for: id))
            #expect(context.sourceManager.path(of: file) == "__bundled_\(Self.variance)")
            #expect(context.sourceManager.origin(of: file) == .bundledStdlib)
            #expect(context.stdlibSemaSnapshot == nil)
            #expect(context.sourceManager.fileCount == 2)
        }
        #expect(contexts[1].kir != nil)
        let fixture = SemaFixture(surface: "KVariance", source: source, bundledStdlibFiles: paths)
        let (sema, interner) = try fixture.shared()
        let id = try #require(sema.symbols.lookup(fqName: ["kotlin", "reflect", "KVariance"].map(interner.intern)))
        #expect(sema.symbols.sourceFileID(for: id) == FileID(rawValue: 0))
    }
}
