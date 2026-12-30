#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct ImportedAccessorSymbolSetupTests {
    @Test(arguments: [false, true], [false, true])
    func preservesAccessorSetupAndExistingIDs(klib: Bool, reuse: Bool) throws {
        for shape in ["top", "member", "extension"] {
            for emptyLinks in [false, true] {
                let symbols = SymbolTable()
                let types = TypeSystem()
                types.symbolTable = symbols
                let interner = StringInterner()
                let diagnostics = DiagnosticEngine()
                let owner: SymbolID? = shape == "member" ? symbols.define(
                    kind: .class, name: interner.intern("Owner"),
                    fqName: ["probe", "Owner"].map(interner.intern), declSite: nil,
                    visibility: .public, flags: [.importedLibrary]
                ) : nil
                let fq = (owner == nil ? ["probe", "value"] : ["probe", "Owner", "value"]).map(interner.intern)
                let property = symbols.define(
                    kind: .property, name: interner.intern("value"), fqName: fq,
                    declSite: nil, visibility: .private, flags: [.importedLibrary]
                )
                let isExtension = shape == "extension"
                let createsSetter = !emptyLinks || isExtension

                func existingAccessor(_ name: String, id: Int32) -> SymbolID {
                    if klib && isExtension {
                        // Klib IR may supply a negative accessor ID before a
                        // corresponding semantic symbol exists.
                        return SymbolID(rawValue: id)
                    }
                    return symbols.define(
                        kind: .function, name: interner.intern(name),
                        fqName: fq + [interner.intern("$" + name)], declSite: nil,
                        visibility: .public, flags: [.synthetic, .importedLibrary]
                    )
                }
                let oldGetter = reuse ? existingAccessor("get", id: -501) : nil
                let oldSetter = reuse && createsSetter ? existingAccessor("set", id: -502) : nil
                if let oldGetter { symbols.setExtensionPropertyGetterAccessor(oldGetter, for: property) }
                if let oldSetter { symbols.setExtensionPropertySetterAccessor(oldSetter, for: property) }

                let record = DataFlowSemaPhase.ImportedLibrarySymbolRecord(
                    kind: .property, visibility: .private, fqName: fq, typeSignature: "I",
                    propertyReceiverTypeSignature: isExtension ? "I" : nil,
                    propertyGetterExternalLinkName: emptyLinks ? "" : "probe_get",
                    propertySetterExternalLinkName: emptyLinks ? "" : "probe_set",
                    propertyGetterAbiReturnTypeSignature: "B", isMutable: true
                )
                let binding = DataFlowSemaPhase.ImportedLibraryBinding(
                    record: record, symbol: property, metadataPath: "/fixture/metadata.bin",
                    inlineKIRDir: nil, isStdlibArtifact: false, isKlib: klib
                )
                var pending: [(subtype: SymbolID, superFQName: [InternedString])] = []
                DataFlowSemaPhase().applyImportedBinding(
                    binding, symbols: symbols, types: types, diagnostics: diagnostics,
                    interner: interner, importedInlineFunctions: ImportedInlineFunctionStore(),
                    pendingSupertypeEdges: &pending, cache: nil, isStdlibArtifact: binding.isStdlibArtifact
                )
                let expectedReceiver: TypeID? = isExtension ? types.intType : owner.map {
                    types.make(.classType(ClassType(classSymbol: $0, args: [], nullability: .nonNull)))
                }
                let getter = try #require(symbols.extensionPropertyGetterAccessor(for: property))
                if let oldGetter { #expect(getter == oldGetter) }
                let getterInfo = try #require(symbols.symbol(getter))
                #expect(getterInfo.fqName == fq + [interner.intern("$get")])
                #expect(interner.resolve(getterInfo.name) == "get")
                #expect(getterInfo.visibility == (isExtension || reuse ? .public : .private))
                #expect(symbols.parentSymbol(for: getter) == property)
                #expect(symbols.accessorOwnerProperty(for: getter) == property)
                #expect(symbols.functionSignature(for: getter)?.receiverType == expectedReceiver)
                #expect(symbols.functionSignature(for: getter)?.returnType == types.intType)
                #expect(symbols.functionABIReturnType(for: getter) == types.byteType)
                #expect(symbols.externalLinkName(for: getter) == (emptyLinks ? nil : "probe_get"))

                if createsSetter {
                    let setter = try #require(symbols.extensionPropertySetterAccessor(for: property))
                    if let oldSetter { #expect(setter == oldSetter) }
                    let setterInfo = try #require(symbols.symbol(setter))
                    #expect(setterInfo.fqName == fq + [interner.intern("$set")])
                    #expect(interner.resolve(setterInfo.name) == "set")
                    #expect(setterInfo.visibility == .public)
                    #expect(symbols.parentSymbol(for: setter) == property)
                    #expect(symbols.accessorOwnerProperty(for: setter) == property)
                    #expect(symbols.functionSignature(for: setter)?.receiverType == expectedReceiver)
                    #expect(symbols.functionSignature(for: setter)?.parameterTypes == [types.intType])
                    #expect(symbols.functionSignature(for: setter)?.returnType == types.unitType)
                    #expect(symbols.externalLinkName(for: setter) == (emptyLinks ? nil : "probe_set"))
                } else {
                    #expect(symbols.extensionPropertySetterAccessor(for: property) == nil)
                }
                #expect(!diagnostics.hasError)
            }
        }
    }
}
#endif
