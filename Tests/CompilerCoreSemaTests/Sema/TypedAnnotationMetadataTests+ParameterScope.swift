@testable import CompilerCore
import Testing

extension TypedAnnotationMetadataTests {
    private struct ParameterScope {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        func define(
            _ kind: SymbolKind, _ spelling: String, owner: String? = nil, flags: SymbolFlags = []
        ) -> SymbolID {
            let name = interner.intern(spelling)
            return symbols.define(
                kind: kind, name: name, fqName: owner.map { [interner.intern($0), name] } ?? [name],
                declSite: nil, visibility: .public, flags: flags
            )
        }

        func parameters(of owner: SymbolID) -> [InternedString: SymbolID]? {
            LeanParser.typeAnnotationParameters(for: owner, symbols: symbols, types: types)
        }
    }

    @Test
    func annotationParameterScopeLoadsEachOwnerOnlyWhenCaptured() {
        let scope = ParameterScope()
        let outer = scope.define(.class, "Outer", flags: [.importedLibrary])
        let parameter = scope.define(.typeParameter, "OuterParameter")
        let nested = scope.define(.class, "Nested")
        let inner = scope.define(.class, "Inner", flags: [.innerClass])
        let local = scope.define(.class, "Local", flags: [.localDeclSynthetic])
        for child in [nested, inner, local] {
            scope.symbols.setParentSymbol(outer, for: child)
        }
        var loads = 0
        scope.symbols.setLazyImportedMetadataLoader(lazyShells: [outer]) { id in
            guard id == outer else { return }
            loads += 1
            scope.types.setNominalTypeParameterSymbols([parameter], for: id)
        }
        defer { scope.symbols.setLazyImportedMetadataLoader(nil) }

        #expect(scope.parameters(of: nested) == [:])
        #expect(loads == 0)
        let expected = [scope.interner.intern("OuterParameter"): parameter]
        #expect(scope.parameters(of: inner) == expected)
        #expect(scope.parameters(of: local) == expected)
        #expect(loads == 1)
    }

    @Test
    func annotationParameterRowsAreConsumedBeforeReplacement() {
        let scope = ParameterScope()
        let alias = scope.define(.typeAlias, "Alias")
        let nominal = scope.define(.typeParameter, "T", owner: "Nominal")
        let aliasParameter = scope.define(.typeParameter, "T", owner: "Alias")
        let separate = scope.define(.typeParameter, "U")
        let function = scope.define(.function, "apply")
        let functionParameter = scope.define(.typeParameter, "V")
        scope.types.setNominalTypeParameterSymbols([nominal, separate], for: alias)
        scope.symbols.setTypeAliasTypeParameters([aliasParameter], for: alias)
        scope.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: scope.types.unitType, typeParameterSymbols: [functionParameter]),
            for: function
        )
        scope.symbols.setParentSymbol(alias, for: function)

        #expect(nominal != aliasParameter)
        #expect(scope.parameters(of: function) == [
            scope.interner.intern("T"): aliasParameter,
            scope.interner.intern("U"): separate,
            scope.interner.intern("V"): functionParameter,
        ])
    }

    @Test
    func annotationParameterScopeRejectsCyclicParentsWithoutPartialBindings() {
        let scope = ParameterScope()
        let function = scope.define(.function, "f")
        let missingOwner = SymbolID(rawValue: Int32.min)
        let parameter = scope.define(.typeParameter, "T")
        scope.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: scope.types.unitType, typeParameterSymbols: [parameter]),
            for: function
        )
        scope.symbols.setParentSymbol(function, for: missingOwner)
        #expect(scope.parameters(of: missingOwner) == [scope.interner.intern("T"): parameter])
        scope.symbols.setParentSymbol(missingOwner, for: function)
        #expect(scope.parameters(of: missingOwner) == nil)
    }
}
