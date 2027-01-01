#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct HeaderDuplicateDeclarationPolicyTests {
    @Test
    func callableAndPropertyConflictRules() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let interner = StringInterner()
        func existing(_ kind: SymbolKind, _ spelling: String) throws -> SemanticSymbol {
            let name = interner.intern(spelling)
            let id = symbols.define(
                kind: kind, name: name, fqName: [name],
                declSite: nil, visibility: .public
            )
            return try #require(symbols.symbol(id))
        }
        let packageSymbol = try existing(.package, "packageProbe")
        let function = try existing(.function, "functionProbe")
        let constructor = try existing(.constructor, "constructorProbe")
        let property = try existing(.property, "propertyProbe")
        let nominal = try existing(.class, "classProbe")
        let field = try existing(.field, "fieldProbe")

        #expect(!phase.hasDeclarationConflict(newKind: .property, existing: []))
        #expect(!phase.hasDeclarationConflict(newKind: .package, existing: [field]))
        #expect(!phase.hasDeclarationConflict(newKind: .property, existing: [packageSymbol]))
        let callableKinds: [SymbolKind] = [.function, .constructor]
        for kind in callableKinds {
            #expect(!phase.hasDeclarationConflict(
                newKind: kind, existing: [packageSymbol, function, constructor, property, nominal]
            ))
            #expect(phase.hasDeclarationConflict(newKind: kind, existing: [field]))
        }
        #expect(!phase.hasDeclarationConflict(newKind: .class, existing: [function, constructor]))
        #expect(phase.hasDeclarationConflict(newKind: .class, existing: [property]))
        #expect(!phase.hasDeclarationConflict(newKind: .property, existing: [function, constructor]))
        #expect(phase.hasDeclarationConflict(newKind: .property, existing: [property]))
        #expect(!phase.hasDeclarationConflict(
            newKind: .property, existing: [property], newIsExtensionProperty: true
        ))
        #expect(phase.hasDeclarationConflict(newKind: .field, existing: [function]))
    }

    @Test
    func matchingExtensionAndContextPropertiesReportSameDiagnostic() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let interner = StringInterner()
        let types = TypeSystem()
        let extName = interner.intern("extensionProbe")
        let extFQName = [extName]
        let firstExtension = symbols.define(
            kind: .property, name: extName, fqName: extFQName,
            declSite: nil, visibility: .public, flags: [.expectDeclaration], isExtensionProperty: true
        )
        let nextExtension = symbols.define(
            kind: .property, name: extName, fqName: extFQName,
            declSite: nil, visibility: .public, isExtensionProperty: true
        )
        #expect(firstExtension != nextExtension)
        symbols.setExtensionPropertyReceiverType(types.intType, for: firstExtension)
        let extensionDiagnostics = DiagnosticEngine()
        phase.checkAndReportDuplicateExtensionPropertyReceiver(
            propertySymbol: nextExtension, receiverType: types.stringType, fqName: extFQName,
            range: nil, newFlags: [], symbols: symbols, diagnostics: extensionDiagnostics
        )
        phase.checkAndReportDuplicateExtensionPropertyReceiver(
            propertySymbol: nextExtension, receiverType: types.intType, fqName: extFQName,
            range: nil, newFlags: [.actualDeclaration], symbols: symbols, diagnostics: extensionDiagnostics
        )
        #expect(extensionDiagnostics.diagnostics.isEmpty)
        phase.checkAndReportDuplicateExtensionPropertyReceiver(
            propertySymbol: nextExtension, receiverType: types.intType, fqName: extFQName,
            range: nil, newFlags: [], symbols: symbols, diagnostics: extensionDiagnostics
        )

        let contextName = interner.intern("contextProbe")
        let contextFQName = [contextName]
        let firstContext = symbols.define(
            kind: .property, name: contextName, fqName: contextFQName,
            declSite: nil, visibility: .public, flags: [.expectDeclaration], isContextProperty: true
        )
        let nextContext = symbols.define(
            kind: .property, name: contextName, fqName: contextFQName,
            declSite: nil, visibility: .public, isContextProperty: true
        )
        #expect(firstContext != nextContext)
        let getterName = interner.intern("contextProbeGetter")
        let getter = symbols.define(
            kind: .function, name: getterName, fqName: [getterName],
            declSite: nil, visibility: .public
        )
        symbols.setExtensionPropertyGetterAccessor(getter, for: firstContext)
        symbols.setFunctionSignature(
            FunctionSignature(
                contextParameterTypes: [types.intType], parameterTypes: [], returnType: types.intType
            ),
            for: getter
        )
        let contextDiagnostics = DiagnosticEngine()
        phase.checkAndReportDuplicateContextPropertyParameters(
            propertySymbol: nextContext, contextParameterTypes: [types.stringType], fqName: contextFQName,
            range: nil, newFlags: [], topLevelVisibility: .public, topLevelFileID: .invalid,
            symbols: symbols, diagnostics: contextDiagnostics
        )
        phase.checkAndReportDuplicateContextPropertyParameters(
            propertySymbol: nextContext, contextParameterTypes: [types.intType], fqName: contextFQName,
            range: nil, newFlags: [.actualDeclaration], topLevelVisibility: .public, topLevelFileID: .invalid,
            symbols: symbols, diagnostics: contextDiagnostics
        )
        #expect(contextDiagnostics.diagnostics.isEmpty)
        phase.checkAndReportDuplicateContextPropertyParameters(
            propertySymbol: nextContext, contextParameterTypes: [types.intType], fqName: contextFQName,
            range: nil, newFlags: [], topLevelVisibility: .public, topLevelFileID: .invalid,
            symbols: symbols, diagnostics: contextDiagnostics
        )

        #expect(extensionDiagnostics.diagnostics == contextDiagnostics.diagnostics)
        let diagnostic = try #require(contextDiagnostics.diagnostics.first)
        #expect(contextDiagnostics.diagnostics.count == 1)
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.code == "KSWIFTK-SEMA-0001")
        #expect(diagnostic.message == "Duplicate declaration in the same package scope.")
        #expect(diagnostic.primaryRange == nil)
    }
}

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

    @Test(arguments: [false, true])
    func primitiveAndDurationCompanionAnchorsPreserveOwnershipAndOrder(preexisting: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let interner = StringInterner()
        var expectedByteCompanion: SymbolID?
        var expectedLongCompanion: SymbolID?
        if preexisting {
            let pkg = phase.ensurePackage(path: ["kotlin"], symbols: symbols, interner: interner)
            let byte = phase.ensureClassSymbol(named: "Byte", in: pkg, symbols: symbols, interner: interner)
            let name = interner.intern("Companion")
            let path = pkg + [interner.intern("Byte"), name]
            let factory = symbols.define(kind: .function, name: name, fqName: path, declSite: nil, visibility: .private)
            expectedByteCompanion = symbols.define(kind: .object, name: name, fqName: path,
                                                   declSite: nil, visibility: .public, flags: [.synthetic, .importedLibrary])
            #expect(symbols.lookupAll(fqName: path) == [factory, expectedByteCompanion!])
            // Do not let a later nominal collision replace the recorded mapping.
            let long = phase.ensureClassSymbol(named: "Long", in: pkg, symbols: symbols, interner: interner)
            let mapped = symbols.define(kind: .object, name: name, fqName: pkg + [interner.intern("Long"), name],
                                        declSite: nil, visibility: .public, flags: [.synthetic, .static])
            symbols.setParentSymbol(long, for: mapped)
            symbols.setCompanionObjectSymbol(mapped, for: long)
            expectedLongCompanion = mapped
            #expect(symbols.companionObjectSymbol(for: byte) == nil)
        }
        phase.registerSyntheticPrimitiveCompanionAnchors(symbols: symbols, interner: interner)
        phase.registerSyntheticDurationStubs(symbols: symbols, interner: interner)
        let first = symbols.allSymbols().map(\.id)
        for path in [["kotlin", "Byte"], ["kotlin", "Long"], ["kotlin", "Short"], ["kotlin", "time", "Duration"]] {
            let fqName = path.map(interner.intern)
            let owner = try #require(symbols.lookup(fqName: fqName))
            let companion = try #require(symbols.companionObjectSymbol(for: owner))
            let member = try #require(symbols.symbol(companion))
            #expect(member.kind == .object)
            #expect(member.fqName == fqName + [interner.intern("Companion")])
            #expect(symbols.parentSymbol(for: companion) == owner)
            if path.last == "Byte", let expectedByteCompanion {
                #expect(companion == expectedByteCompanion)
                #expect(member.flags == [.synthetic, .importedLibrary])
            } else {
                #expect(member.flags == [.synthetic, .static])
            }
            if path.last == "Long", let expectedLongCompanion {
                #expect(companion == expectedLongCompanion)
            }
        }
        for path in [["kotlin"], ["kotlin", "time"]] {
            let package = try #require(symbols.lookup(fqName: path.map(interner.intern)))
            let declaration = try #require(symbols.symbol(package))
            #expect(declaration.kind == .package)
            #expect(declaration.flags == [.synthetic])
        }
        phase.registerSyntheticPrimitiveCompanionAnchors(symbols: symbols, interner: interner)
        phase.registerSyntheticDurationStubs(symbols: symbols, interner: interner)
        #expect(symbols.allSymbols().map(\.id) == first)
    }
}

@Suite struct DeclarationModifierConflictTests {
    @Test(arguments: ["open inner data", "data inner open"])
    func classConflictsFollowPairOrder(modifiers: String) throws {
        let declaration = "\(modifiers) class D(val x: Int)"
        try checkDiagnostics(
            for: "\n\(declaration)\n",
            at: declaration,
            expected: [
                ("KSWIFTK-SEMA-0402", "modifier 'data' is incompatible with 'inner'."),
                ("KSWIFTK-SEMA-0402", "modifier 'inner' is incompatible with 'data'."),
                ("KSWIFTK-SEMA-0402", "modifier 'open' is incompatible with 'data'."),
            ]
        )
    }

    @Test func topLevelFunctionKeepsApplicabilityForUncoveredModifier() throws {
        let declaration = "open final abstract fun f() {}"
        try checkDiagnostics(
            for: "\n\(declaration)\n",
            at: declaration,
            expected: [
                ("KSWIFTK-SEMA-0400", "modifier 'abstract' is not applicable to 'top level function'."),
                ("KSWIFTK-SEMA-0402", "modifier 'final' is incompatible with 'abstract'."),
                ("KSWIFTK-SEMA-0402", "modifier 'open' is incompatible with 'final'."),
            ]
        )
    }

    @Test func interfacePropertyConflictSuppressesPositionError() throws {
        let declaration = "open final abstract val p: Int"
        try checkDiagnostics(
            for: "interface Owner {\n    \(declaration)\n}",
            at: declaration,
            expected: [
                ("KSWIFTK-SEMA-MODIFIER-CONFLICT", "'p' cannot be final in interface 'Owner'. Interface members cannot be final."),
                ("KSWIFTK-SEMA-0402", "modifier 'abstract' is incompatible with 'final'."),
                ("KSWIFTK-SEMA-0402", "modifier 'final' is incompatible with 'abstract'."),
                ("KSWIFTK-SEMA-0402", "modifier 'open' is incompatible with 'final'."),
            ]
        )
    }

    private func checkDiagnostics(
        for source: String,
        at declaration: String,
        expected: [(code: String, message: String)]
    ) throws {
        let ctx = try semaContext(
            from: source,
            expecting: expected.map { .error($0.code, containing: $0.message) },
            includeStdlib: false
        )
        let diagnostics = ctx.errorDiagnostics
        #expect(diagnostics.map(\.code) == expected.map(\.code))
        #expect(diagnostics.map(\.message) == expected.map(\.message))
        let utf8 = Array(source.utf8)
        for diagnostic in diagnostics {
            let range = try #require(diagnostic.primaryRange)
            let offsets = range.start.offset ..< range.end.offset
            try #require(offsets.lowerBound >= 0 && offsets.upperBound <= utf8.count)
            #expect(String(decoding: utf8[offsets], as: UTF8.self) == declaration)
        }
    }
}

@Suite struct MemberSiteModifierDiagnosticsTests {
    @Test func interfaceMemberOrderAndConflictSuppression() throws {
        let diagnostics = try validatePositions("""
        interface I {
            external final internal fun first(): Int
            external abstract final open public internal fun second(): Int
            external internal val value: Int
            internal class Nested
        }
        """)
        #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }.map(\.message) == [
            "modifier 'internal' is not applicable inside 'interface'.",
            "modifier 'final' is not applicable inside 'interface'.",
            "members of interfaces cannot be external.",
            "members of interfaces cannot be external.",
            "modifier 'internal' is not applicable inside 'interface'.",
            "modifier 'internal' is not applicable inside 'interface'.",
        ])
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0402" && $0.message.hasPrefix("modifier 'final'") })
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0402" && $0.message.hasPrefix("modifier 'internal'") })
    }

    @Test func annotationMembersUseOverrideTokenAndSuppressVisibilityConflicts() throws {
        let source = """
        annotation class A {
            override protected fun first() {}
            public internal override val second: Int = 1
            private override fun third() {}
            private class Nested
        }
        """
        let diagnostics = try validatePositions(source)
        let positional = diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }
        #expect(positional.map(\.message) == [
            "modifier 'protected' is not applicable inside 'annotation class'.",
            "modifier 'override' is not applicable inside 'annotation class'.",
            "modifier 'override' is not applicable inside 'annotation class'.",
        ])
        let utf8 = Array(source.utf8)
        let overrideTokens = positional.filter { $0.message.hasPrefix("modifier 'override'") }
        #expect(overrideTokens.count == 2)
        for diagnostic in overrideTokens {
            let range = try #require(diagnostic.primaryRange)
            #expect(String(decoding: utf8[range.start.offset..<range.end.offset], as: UTF8.self) == "override")
        }
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0402" && $0.message.hasPrefix("modifier 'override'") })
    }

    @Test func missingOverrideKeywordUsesDeclarationRange() {
        let arena = ASTArena()
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let range = SourceRange(
            start: .init(file: FileID(rawValue: 0), offset: 2),
            end: .init(file: FileID(rawValue: 0), offset: 20)
        )
        let member = arena.appendDecl(.funDecl(.init(
            range: range, name: interner.intern("member"), modifiers: [.override]
        )))
        let validator = DeclarationPositionValidator(astArena: arena, interner: interner, diagnostics: diagnostics)
        validator.validate(declID: member, site: .nominal(.init(
            kind: .annotationClass, isLocal: false, ownerModifiers: []
        )))
        let positional = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }
        #expect(positional.map(\.message) == ["modifier 'override' is not applicable inside 'annotation class'."])
        #expect(positional.map(\.primaryRange) == [range])
    }

    private func validatePositions(_ source: String) throws -> [Diagnostic] {
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let diagnostics = DiagnosticEngine()
        let validator = DeclarationPositionValidator(astArena: ast.arena, interner: ctx.interner, diagnostics: diagnostics)
        let file = try #require(ast.sortedFiles.first)
        for declaration in file.topLevelDecls {
            validator.validate(declID: declaration, site: .file)
        }
        return diagnostics.diagnostics
    }
}
#endif
