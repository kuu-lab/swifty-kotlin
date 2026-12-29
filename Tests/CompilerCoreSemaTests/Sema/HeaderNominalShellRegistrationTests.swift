#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct HeaderNominalShellRegistrationTests {
    @Test
    func syntheticNominalClaimsFollowRecordedSourceOwnership() throws {
        struct Case {
            let path: String
            let origin: SourceOrigin
            let provenance: JVMSourceProvenance?
            let flags: SymbolFlags
            let claim: Bool
            let duplicate: Bool
            init(_ path: String, _ origin: SourceOrigin, _ provenance: JVMSourceProvenance? = nil,
                 flags: SymbolFlags = [], claim: Bool, duplicate: Bool) {
                self.path = path; self.origin = origin; self.provenance = provenance
                self.flags = flags; self.claim = claim; self.duplicate = duplicate
            }
        }
        let cases: [Case] = [
            .init("__bundled_fixture/Anchor.kt", .user, claim: false, duplicate: true),
            .init("<kswiftk-jvm>/Anchor.kt", .user, claim: false, duplicate: true),
            .init("Ordinary.kt", .user, claim: false, duplicate: true),
            .init("__bundled_fixture/Anchor.kt", .bundledStdlib, claim: true, duplicate: false),
            .init("RenamedNative.kt", .bundledStdlib, claim: true, duplicate: false),
            .init("<kswiftk-jvm>/Anchor.kt", .residualStdlib, claim: true, duplicate: false),
            .init("RenamedCatalog.kt", .residualStdlib, claim: true, duplicate: false),
            .init("<kswiftk-jvm>/platform/Anchor.kt", .residualStdlib, .jdkPlatform, claim: true, duplicate: false),
            .init("RenamedJDK.kt", .residualStdlib, .jdkPlatform, claim: true, duplicate: false),
            .init("RenamedStream.kt", .residualStdlib, .jdkStreamPlatform, claim: true, duplicate: false),
            .init("<kswiftk-jvm-import>/Anchor.kt", .residualStdlib, .importedClassfile, claim: false, duplicate: true),
            .init("<kswiftk-jvm>/SpoofClassfile.kt", .residualStdlib, .importedClassfile, claim: false, duplicate: true),
            .init("<kswiftk-jvm>/SpoofImported.kt", .residualStdlib, .importedProjection, claim: false, duplicate: true),
            .init("<kswiftk-jvm>/SpoofPlugin.kt", .residualStdlib, .pluginGenerated, claim: false, duplicate: true),
            .init("__bundled_fixture/Anchor.kt", .bundledStdlib, flags: [.expectDeclaration], claim: false, duplicate: false),
            .init("__bundled_fixture/Anchor.kt", .bundledStdlib, flags: [.actualDeclaration], claim: false, duplicate: false),
        ]
        for test in cases {
            let phase = DataFlowSemaPhase()
            let sources = SourceManager()
            let fileID = sources.addFile(path: test.path, contents: Data("package fixture\ninterface Anchor".utf8),
                                         origin: test.origin, jvmProvenance: test.provenance)
            let interner = StringInterner()
            let symbols = SymbolTable()
            let package = [interner.intern("fixture")]
            let name = interner.intern("Anchor")
            let fqName = package + [name]
            let placeholder = symbols.define(kind: .interface, name: name, fqName: fqName,
                                             declSite: nil, visibility: .public, flags: [.synthetic])
            let range = SourceRange(start: SourceLocation(file: fileID, offset: 0),
                                    end: SourceLocation(file: fileID, offset: 1))
            let file = ASTFile(fileID: fileID, packageFQName: package, imports: [],
                               topLevelDecls: [], scriptBody: [])
            let reused = phase.reusableSyntheticDeclarationSymbol(
                kind: .interface, fqName: fqName, declarationFlags: test.flags,
                file: file, sourceManager: sources, symbols: symbols
            )
            #expect(reused == (test.claim ? placeholder : nil), "\(test.path)")
            let diagnostics = DiagnosticEngine()
            let declared = phase.defineTopLevelSymbol(
                declaration: (kind: .interface, name: name, range: range, visibility: .public, flags: test.flags),
                decl: .interfaceDecl(InterfaceDecl(range: range, name: name, modifiers: [])),
                file: file, symbols: symbols, scope: BaseScope(parent: nil, symbols: symbols),
                sourceManager: sources, diagnostics: diagnostics, interner: interner
            )
            if test.claim { #expect(declared == placeholder, "\(test.path)") }
            #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" } == test.duplicate,
                    "\(test.path): \(diagnostics.diagnostics)")
            #expect(symbols.symbol(placeholder)?.flags.contains(.synthetic) == !test.claim, "\(test.path)")
        }
    }

    @Test
    func syntheticShellReuseAndVisibility() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let interner = StringInterner()
        let pkg = [interner.intern("shellProbe")]

        let interface = phase.ensureInterfaceSymbol(
            named: "Interface", in: pkg, symbols: symbols, interner: interner, visibility: .internal
        )
        let enumeration = phase.ensureEnumClassSymbol(
            named: "Enum", in: pkg, symbols: symbols, interner: interner
        )
        let annotation = phase.ensureAnnotationClassSymbol(
            named: "Annotation", in: pkg, symbols: symbols, interner: interner
        )
        let entries: [(SymbolID, String, SymbolKind, Visibility)] = [
            (interface, "Interface", .interface, .internal),
            (enumeration, "Enum", .enumClass, .public),
            (annotation, "Annotation", .annotationClass, .public),
        ]
        for (id, spelling, kind, visibility) in entries {
            let symbol = try #require(symbols.symbol(id))
            #expect(symbol.kind == kind)
            #expect(symbol.visibility == visibility)
            #expect(symbol.fqName == pkg + [interner.intern(spelling)])
            #expect(symbol.flags == [.synthetic])
            #expect(symbol.declSite == nil)
            #expect(symbols.parentSymbol(for: id) == nil)
        }
        #expect(phase.ensureInterfaceSymbol(
            named: "Interface", in: pkg, symbols: symbols, interner: interner
        ) == interface)
        #expect(phase.ensureEnumClassSymbol(
            named: "Enum", in: pkg, symbols: symbols, interner: interner
        ) == enumeration)
        #expect(phase.ensureAnnotationClassSymbol(
            named: "Annotation", in: pkg, symbols: symbols, interner: interner
        ) == annotation)
        #expect(symbols.symbol(interface)?.visibility == .internal)

        // These three helpers deliberately reuse any existing FQName match.
        // The class helper has a separate kind-filtered lookup policy.
        let collision = interner.intern("Collision")
        let existing = symbols.define(
            kind: .property, name: collision, fqName: pkg + [collision],
            declSite: nil, visibility: .private
        )
        #expect(phase.ensureInterfaceSymbol(
            named: "Collision", in: pkg, symbols: symbols, interner: interner
        ) == existing)
        #expect(phase.ensureEnumClassSymbol(
            named: "Collision", in: pkg, symbols: symbols, interner: interner
        ) == existing)
        #expect(phase.ensureAnnotationClassSymbol(
            named: "Collision", in: pkg, symbols: symbols, interner: interner
        ) == existing)
        #expect(symbols.symbol(existing)?.visibility == .private)
        #expect(symbols.symbol(existing)?.kind == .property)
        #expect(symbols.lookupAll(fqName: pkg + [collision]) == [existing])
    }
}
#endif
