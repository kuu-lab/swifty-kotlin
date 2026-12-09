
package enum MangledDeclKind {
    case automatic
    case getter
    case setter
}

package final class NameMangler {
    package init() {}

    package func mangle(
        moduleName: String,
        symbol: SemanticSymbol,
        signature: String,
        declKind: MangledDeclKind = .automatic,
        nameResolver: ((InternedString) -> String)? = nil
    ) -> String {
        let components = symbol.fqName.map { render(name: $0, nameResolver: nameResolver) }
        let kindTag: NativeNameManglingKindTag = switch symbol.kind {
        case .package: .package
        case .class: .class
        case .interface: .interface
        case .object: .object
        case .enumClass: .enumClass
        case .annotationClass: .annotationClass
        case .typeAlias: .typeAlias
        case .function: .function
        case .constructor: .constructor
        case .property: .property
        case .field: .field
        case .backingField: .backingField
        case .typeParameter: .typeParameter
        case .valueParameter: .valueParameter
        case .local: .local
        case .label: .label
        }
        let declKindTag: NativeNameManglingDeclKindTag = switch declKind {
        case .automatic: .automatic
        case .getter: .getter
        case .setter: .setter
        }
        return requireLeanResult(mangleNativeNameWithLean(
            moduleName: moduleName,
            fqComponents: components,
            symbolKind: kindTag,
            declKind: declKindTag,
            signature: signature
        ))
    }

    package func mangle(
        moduleName: String,
        symbol: SemanticSymbol,
        symbols: SymbolTable,
        types: TypeSystem,
        declKind: MangledDeclKind = .automatic,
        nameResolver: ((InternedString) -> String)? = nil
    ) -> String {
        let signature = mangledSignature(
            for: symbol,
            symbols: symbols,
            types: types,
            nameResolver: nameResolver
        )
        return mangle(
            moduleName: moduleName,
            symbol: symbol,
            signature: signature,
            declKind: declKind,
            nameResolver: nameResolver
        )
    }

    func mangledSignature(
        for symbol: SemanticSymbol,
        symbols: SymbolTable,
        types: TypeSystem,
        nameResolver: ((InternedString) -> String)? = nil,
        unboxValueClasses: Bool = true,
        preservePlatformNullability: Bool = false
    ) -> String {
        switch symbol.kind {
        case .function, .constructor:
            guard let signature = symbols.functionSignature(for: symbol.id) else {
                return "_"
            }
            let erasedFunctionType = types.make(
                .functionType(
                    FunctionType(
                        contextReceivers: signature.contextParameterTypes,
                        receiver: signature.receiverType,
                        params: signature.parameterTypes,
                        returnType: signature.returnType,
                        isSuspend: signature.isSuspend,
                        nullability: .nonNull
                    )
                )
            )
            return encodeType(
                erasedFunctionType,
                symbols: symbols,
                types: types,
                nameResolver: nameResolver,
                unboxValueClasses: unboxValueClasses,
                preservePlatformNullability: preservePlatformNullability
            )

        case .property, .field, .backingField:
            guard let propertyType = symbols.propertyType(for: symbol.id) else {
                return "_"
            }
            return encodeType(
                propertyType,
                symbols: symbols,
                types: types,
                nameResolver: nameResolver,
                unboxValueClasses: unboxValueClasses,
                preservePlatformNullability: preservePlatformNullability
            )

        case .typeAlias:
            guard let underlyingType = symbols.typeAliasUnderlyingType(for: symbol.id) else {
                return "_"
            }
            return encodeType(
                underlyingType,
                symbols: symbols,
                types: types,
                nameResolver: nameResolver,
                unboxValueClasses: unboxValueClasses,
                preservePlatformNullability: preservePlatformNullability
            )

        default:
            return "_"
        }
    }

    private func render(name: InternedString, nameResolver: ((InternedString) -> String)?) -> String {
        if let nameResolver {
            return nameResolver(name)
        }
        return String(name.rawValue)
    }

    func encodeType(
        _ type: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        nameResolver: ((InternedString) -> String)?,
        unboxValueClasses: Bool = true,
        preservePlatformNullability: Bool = false
    ) -> String {
        var input = TypeSignatureInput(
            symbols: symbols,
            types: types,
            resolveName: { self.render(name: $0, nameResolver: nameResolver) },
            unboxValueClasses: unboxValueClasses,
            preservePlatformNullability: preservePlatformNullability
        )
        input.append(type)
        return requireLeanResult(LeanParser.typeSignatureEncoding(input.words))
    }
}

extension NameMangler {
    /// Returns a stable, module-unique suffix for a class based on its fully
    /// qualified name. Length-prefixed encoding avoids ambiguity when components
    /// contain separators or digits, so e.g. `A.B` and `AB` cannot collide.
    package static func enumClassNameSuffix(for fqName: [InternedString], interner: StringInterner) -> String {
        fqName.map { component in
            let name = interner.resolve(component)
            return "\(name.count)\(name)"
        }.joined()
    }

    package static func enumOrdinalToNameHelperName(for classSymbol: SemanticSymbol, interner: StringInterner) -> InternedString {
        let suffix = enumClassNameSuffix(for: classSymbol.fqName, interner: interner)
        return interner.intern("$enumOrdinalToName$\(suffix)")
    }

    package static func enumEntryNameHelperName(for entrySymbol: SemanticSymbol, interner: StringInterner) -> InternedString {
        let entryName = interner.resolve(entrySymbol.name)
        let classFqName = Array(entrySymbol.fqName.dropLast())
        let suffix = enumClassNameSuffix(for: classFqName, interner: interner)
        return interner.intern("\(entryName)$enumName$\(suffix)")
    }

    package static func enumEntryOrdinalHelperName(for entrySymbol: SemanticSymbol, interner: StringInterner) -> InternedString {
        let entryName = interner.resolve(entrySymbol.name)
        let classFqName = Array(entrySymbol.fqName.dropLast())
        let suffix = enumClassNameSuffix(for: classFqName, interner: interner)
        return interner.intern("\(entryName)$enumOrdinal$\(suffix)")
    }

    package static func enumEntryDispatchHelperName(
        for functionSymbol: SemanticSymbol,
        interner: StringInterner
    ) -> InternedString {
        enumEntryDispatchHelperName(for: functionSymbol.id, interner: interner)
    }

    package static func enumEntryDispatchHelperName(
        for baseSymbol: SymbolID,
        interner: StringInterner
    ) -> InternedString {
        if let accessor = SyntheticSymbolScheme.decodedPropertyAccessor(baseSymbol) {
            let propertyID = accessor.property.rawValue
            let propertyComponent = propertyID >= 0
                ? String(propertyID)
                : "n\(Int64(propertyID).magnitude)"
            let accessorComponent = accessor.kind == .getter ? "get" : "set"
            return interner.intern("$enumEntryDispatch$property$\(accessorComponent)$\(propertyComponent)")
        }
        return interner.intern("$enumEntryDispatch$\(baseSymbol.rawValue)")
    }
}
