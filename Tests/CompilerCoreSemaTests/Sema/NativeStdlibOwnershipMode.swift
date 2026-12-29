@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache
import Testing

/// Run a declaration contract through one explicit route. Artifact checks must
/// not silently compile the bundled sources if library preparation fails.
enum NativeStdlibOwnershipMode: CaseIterable {
    case none
    case source
    case artifact

    /// Ownership routes for APIs whose synthetic declarations have been retired.
    static var sourceBackedCases: [Self] { [.source, .artifact] }

    /// Keep the no-stdlib failure contract separate from source/artifact ownership.
    static func expectUnresolvedWithoutStdlib(
        source: String,
        expectedCode: String = "KSWIFTK-SEMA-0024",
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        _ = try semaContext(
            from: source, expecting: [.error(expectedCode)],
            includeStdlib: false, stdlibLibraryPath: nil,
            allowDefaultStdlibLibrary: false, sourceLocation: sourceLocation
        )
    }

    func context(for source: String) throws -> CompilationContext {
        let archive: String?
        if self == .artifact {
            TestStdlibCache.shared.prepare()
            let prepared: String = try #require(CompilerOptions.defaultStdlibLibraryPath)
            archive = prepared
        } else {
            archive = nil
        }

        let path = "/virtual/native-stdlib-owner.kt"
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: self == .source,
            stdlibLibraryPath: archive, allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        return ctx
    }

    func matchesOrigin(of id: SymbolID, in ctx: CompilationContext) -> Bool {
        guard let symbols = ctx.sema?.symbols, let declaration = symbols.symbol(id) else { return false }
        let imported = declaration.flags.contains(.importedLibrary)
        switch self {
        case .none:
            return !imported && declaration.declSite == nil && symbols.isSyntheticStubSymbol(id)
        case .source:
            return !imported && declaration.declSite.flatMap {
                ctx.sourceManager.origin(of: $0.start.file)
            } == .bundledStdlib
        case .artifact:
            return imported && symbols.isImportedStdlibSymbol(id) && !symbols.isSyntheticStubSymbol(id)
        }
    }
}
