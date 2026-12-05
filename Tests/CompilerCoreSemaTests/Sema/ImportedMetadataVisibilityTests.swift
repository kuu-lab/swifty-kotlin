@testable import CompilerCore
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct ImportedMetadataVisibilityTests {
    @Test
    func visibilitySurvivesMetadataRoundTripAndLegacyDefaultsPublic() throws {
        let records = [
            MetadataRecord(kind: .function, visibility: .internal, mangledName: "internalFn", fqName: "demo.internalFn"),
            MetadataRecord(kind: .property, visibility: .private, mangledName: "secret", fqName: "demo.secret"),
            MetadataRecord(kind: .class, visibility: .protected, mangledName: "Nested", fqName: "demo.Nested"),
            MetadataRecord(kind: .function, mangledName: "publicFn", fqName: "demo.publicFn"),
        ]
        let text = MetadataEncoder().serialize(records)
        let decoded = MetadataDecoder().decode(text)
        #expect(decoded.map(\.visibility) == [.internal, .private, .protected, .public])
        #expect(!text.contains("visibility=public"))

        let old = MetadataDecoder().decode("symbols=1\nfunction old fq=demo.old schema=v1 arity=0")
        #expect(try #require(old.first).visibility == .public)
        let invalid = MetadataDecoder().decode("symbols=1\nfunction invalid fq=demo.invalid schema=v1 visibility=invalid")
        #expect(try #require(invalid.first).visibility == .private)
    }

    @Test
    func importedInternalAndPrivateCannotBeCalledFromClient() {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let file = FileID(rawValue: 100)
        func imported(_ name: String, _ visibility: Visibility) -> SemanticSymbol {
            let interned = interner.intern(name)
            let id = symbols.define(
                kind: .function,
                name: interned,
                fqName: [interned],
                declSite: nil,
                visibility: visibility,
                flags: [.importedLibrary]
            )
            return symbols.symbol(id)!
        }
        let checker = VisibilityChecker(symbols: symbols, interner: interner)
        #expect(checker.isAccessible(imported("publicFn", .public), fromFile: file, enclosingClass: nil))
        #expect(!checker.isAccessible(imported("internalFn", .internal), fromFile: file, enclosingClass: nil))
        #expect(!checker.isAccessible(imported("privateFn", .private), fromFile: file, enclosingClass: nil))
        let suppressed = VisibilityChecker(symbols: symbols, interner: interner, invisibleAccessFiles: [file.rawValue])
        #expect(suppressed.isAccessible(imported("publishedApi", .internal), fromFile: file, enclosingClass: nil))

        let className = interner.intern("Hidden")
        let hiddenClass = symbols.define(
            kind: .class, name: className, fqName: [className],
            declSite: nil, visibility: .internal, flags: [.importedLibrary]
        )
        let ctorName = interner.intern("<init>")
        let constructor = symbols.define(
            kind: .constructor, name: ctorName, fqName: [className, ctorName],
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        symbols.setParentSymbol(hiddenClass, for: constructor)
        #expect(!checker.isAccessible(symbols.symbol(constructor)!, fromFile: file, enclosingClass: nil))
    }

    @Test
    func importedInternalAccessHonorsDiagnosticSuppressionWithoutWideningPrivateAccess() {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let file = FileID(rawValue: 100)
        let range = SourceRange(
            start: SourceLocation(file: file, offset: 10),
            end: SourceLocation(file: file, offset: 20)
        )
        let outsideRange = SourceRange(
            start: SourceLocation(file: file, offset: 30),
            end: SourceLocation(file: file, offset: 40)
        )
        diagnostics.addSuppression(code: "INVISIBLE_MEMBER", range: range)

        func imported(_ name: String, _ visibility: Visibility) -> SemanticSymbol {
            let interned = interner.intern(name)
            let id = symbols.define(
                kind: .function,
                name: interned,
                fqName: [interned],
                declSite: nil,
                visibility: visibility,
                flags: [.importedLibrary]
            )
            return symbols.symbol(id)!
        }

        let checker = VisibilityChecker(symbols: symbols, diagnostics: diagnostics, interner: interner)
        let internalSymbol = imported("internalFn", .internal)
        let privateSymbol = imported("privateFn", .private)
        #expect(checker.isAccessible(internalSymbol, fromFile: file, enclosingClass: nil, usageRange: range))
        #expect(!checker.isAccessible(internalSymbol, fromFile: file, enclosingClass: nil, usageRange: outsideRange))
        #expect(!checker.isAccessible(privateSymbol, fromFile: file, enclosingClass: nil, usageRange: range))
    }

    @Test
    func privateAccessKeepsFileLocalAndCompanionScopes() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let file = FileID(rawValue: 100)
        let otherFile = FileID(rawValue: 101)
        func define(
            _ name: String,
            kind: SymbolKind,
            visibility: Visibility,
            declarationFile: FileID? = nil
        ) -> SymbolID {
            let interned = interner.intern(name)
            let declSite = declarationFile.map { fileID in
                let location = SourceLocation(file: fileID, offset: 0)
                return SourceRange(start: location, end: location)
            }
            return symbols.define(
                kind: kind,
                name: interned,
                fqName: [interned],
                declSite: declSite,
                visibility: visibility
            )
        }

        let checker = VisibilityChecker(symbols: symbols, interner: interner)
        let filePrivate = try #require(symbols.symbol(define(
            "FilePrivate", kind: .class, visibility: .private, declarationFile: file
        )))
        #expect(checker.isAccessible(filePrivate, fromFile: file, enclosingClass: nil))
        #expect(!checker.isAccessible(filePrivate, fromFile: otherFile, enclosingClass: nil))

        let local = try #require(symbols.symbol(define("local", kind: .local, visibility: .private)))
        #expect(checker.isAccessible(local, fromFile: otherFile, enclosingClass: nil))

        let owner = define("Owner", kind: .class, visibility: .public)
        let companion = define("Companion", kind: .object, visibility: .public)
        symbols.setCompanionObjectSymbol(companion, for: owner)
        let ownerMember = define("ownerMember", kind: .property, visibility: .private)
        symbols.setParentSymbol(owner, for: ownerMember)
        let ownerMemberSymbol = try #require(symbols.symbol(ownerMember))
        #expect(checker.isAccessible(ownerMemberSymbol, fromFile: otherFile, enclosingClass: companion))

        let companionMember = define("companionMember", kind: .property, visibility: .private)
        symbols.setParentSymbol(companion, for: companionMember)
        let companionMemberSymbol = try #require(symbols.symbol(companionMember))
        #expect(checker.isAccessible(companionMemberSymbol, fromFile: otherFile, enclosingClass: owner))

        let nested = define("Nested", kind: .class, visibility: .public)
        symbols.setParentSymbol(owner, for: nested)
        #expect(checker.isAccessible(ownerMemberSymbol, fromFile: otherFile, enclosingClass: nested))
    }

    @Test
    func importedStdlibTypesCannotBeNamedOrInheritedByClient() throws {
        TestStdlibCache.shared.prepare()
        let sources = [
            "private fun probe(x: kotlin.ranges.IntProgressionIterator): Any = x",
            "abstract class Leak : kotlin.native.ref.WeakReferenceImpl()",
        ]
        for source in sources {
            try withTemporaryFiles(contents: [source]) { paths in
                let ctx = makeCompilationContext(
                    inputs: paths, emit: .executable, allowDefaultStdlibLibrary: true
                )
                try runSema(ctx)
                #expect(ctx.options.stdlibLibraryPath != nil)
                #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                        "\(ctx.diagnostics.diagnostics)")
            }
        }
    }
}
