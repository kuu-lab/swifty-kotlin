#if canImport(Testing)
@testable import CompilerCore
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
#endif
