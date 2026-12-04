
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
        // Library metadata must retain the flexible Java boundary contract.
        // Link-name mangling keeps its historical two-state encoding.
        if preservePlatformNullability, types.nullability(of: type) == .platformType {
            let inner = encodeType(
                types.makeNonNullable(type), symbols: symbols, types: types,
                nameResolver: nameResolver, unboxValueClasses: unboxValueClasses,
                preservePlatformNullability: true
            )
            return "P<\(inner)>"
        }
        switch types.kind(of: type) {
        case .error:
            return "E"

        case .unit:
            return "U"
        case .nullableUnit, .platformUnit:
            return applyNullability("U", nullability: .nullable)

        case let .nothing(nullability):
            return applyNullability("N", nullability: nullability)

        case let .any(nullability):
            return applyNullability("A", nullability: nullability)

        case let .stringStruct(nullability):
            return applyNullability("Lkotlin_String;", nullability: nullability)

        case let .primitive(primitive, nullability):
            let encoded = switch primitive {
            case .boolean:
                "Z"
            case .char:
                "C"
            case .int:
                "I"
            case .long:
                "J"
            case .uint:
                "UI"
            case .ulong:
                "UJ"
            case .ubyte:
                "UB"
            case .ushort:
                "US"
            case .byte:
                "B"
            case .short:
                "S"
            case .float:
                "F"
            case .double:
                "D"
            }
            return applyNullability(encoded, nullability: nullability)

        case let .classType(classType):
            // Value class mangling: for non-null value classes that can be
            // safely unboxed (no implemented interfaces), encode the
            // underlying primitive type instead of the wrapper class name.
            // This matches Kotlin/JVM behavior where `fun f(Meter)` and
            // `fun f(Int)` have the same JVM signature when Meter wraps Int.
            // A `VC<>` wrapper distinguishes the mangled name so that overloads
            // on the wrapper vs. the underlying type do not collide.
            //
            // Value classes that implement interfaces (e.g. ValueTimeMark)
            // must keep their boxed class identity, so they encode as the
            // regular class type and can round-trip through metadata.
            if unboxValueClasses,
               classType.nullability == .nonNull,
               let sym = symbols.symbol(classType.classSymbol),
               sym.flags.contains(.valueType),
               let underlyingType = symbols.effectiveValueClassUnderlyingType(for: classType.classSymbol)
            {
                let underlyingEncoded = encodeType(
                    underlyingType,
                    symbols: symbols,
                    types: types,
                    nameResolver: nameResolver,
                    unboxValueClasses: unboxValueClasses,
                    preservePlatformNullability: preservePlatformNullability
                )
                return "VC<\(underlyingEncoded)>"
            }

            let className: String = if let classSymbol = symbols.symbol(classType.classSymbol) {
                classSymbol.fqName
                    .map { render(name: $0, nameResolver: nameResolver) }
                    .joined(separator: ".")
            } else {
                "sym\(classType.classSymbol.rawValue)"
            }
            var encoded = "L\(className)"
            if !classType.args.isEmpty {
                let args = classType.args.map {
                    encodeTypeArg(
                        $0,
                        symbols: symbols,
                        types: types,
                        nameResolver: nameResolver,
                        unboxValueClasses: unboxValueClasses,
                        preservePlatformNullability: preservePlatformNullability
                    )
                }.joined(separator: ",")
                encoded += "<\(args)>"
            }
            encoded += ";"
            return applyNullability(encoded, nullability: classType.nullability)

        case let .typeParam(typeParam):
            let encoded = "T\(typeParam.symbol.rawValue)"
            return applyNullability(encoded, nullability: typeParam.nullability)

        case let .functionType(functionType):
            var components: [String] = []
            if !functionType.contextReceivers.isEmpty {
                let encodedContextReceivers = functionType.contextReceivers.map {
                    encodeType(
                        $0,
                        symbols: symbols,
                        types: types,
                        nameResolver: nameResolver,
                        unboxValueClasses: unboxValueClasses,
                        preservePlatformNullability: preservePlatformNullability
                    )
                }.joined(separator: ",")
                components.append("C\(functionType.contextReceivers.count)<\(encodedContextReceivers)>")
            }
            if let receiver = functionType.receiver {
                components.append("R\(encodeType(receiver, symbols: symbols, types: types, nameResolver: nameResolver, unboxValueClasses: unboxValueClasses, preservePlatformNullability: preservePlatformNullability))")
            }
            components.append(contentsOf: functionType.params.map {
                encodeType($0, symbols: symbols, types: types, nameResolver: nameResolver, unboxValueClasses: unboxValueClasses, preservePlatformNullability: preservePlatformNullability)
            })
            components.append(encodeType(functionType.returnType, symbols: symbols, types: types, nameResolver: nameResolver, unboxValueClasses: unboxValueClasses, preservePlatformNullability: preservePlatformNullability))
            let prefix = (functionType.isCallableReference ? "K" : "")
                + (functionType.isSuspend ? "SF" : "F")
            let encoded = "\(prefix)\(functionType.params.count)<\(components.joined(separator: ","))>"
            return applyNullability(encoded, nullability: functionType.nullability)

        case let .kClassType(kClassType):
            let argEncoded = encodeType(kClassType.argument, symbols: symbols, types: types, nameResolver: nameResolver, unboxValueClasses: unboxValueClasses, preservePlatformNullability: preservePlatformNullability)
            let encoded = "KC<\(argEncoded)>"
            return applyNullability(encoded, nullability: kClassType.nullability)

        case let .intersection(parts):
            let encodedParts = parts.map {
                encodeType($0, symbols: symbols, types: types, nameResolver: nameResolver, unboxValueClasses: unboxValueClasses, preservePlatformNullability: preservePlatformNullability)
            }.joined(separator: "&")
            return "X<\(encodedParts)>"
        }
    }

    private func encodeTypeArg(
        _ arg: TypeArg,
        symbols: SymbolTable,
        types: TypeSystem,
        nameResolver: ((InternedString) -> String)?,
        unboxValueClasses: Bool,
        preservePlatformNullability: Bool
    ) -> String {
        switch arg {
        case let .invariant(type):
            encodeType(type, symbols: symbols, types: types, nameResolver: nameResolver, unboxValueClasses: unboxValueClasses, preservePlatformNullability: preservePlatformNullability)
        case let .out(type):
            "O<\(encodeType(type, symbols: symbols, types: types, nameResolver: nameResolver, unboxValueClasses: unboxValueClasses, preservePlatformNullability: preservePlatformNullability))>"
        case let .in(type):
            "N<\(encodeType(type, symbols: symbols, types: types, nameResolver: nameResolver, unboxValueClasses: unboxValueClasses, preservePlatformNullability: preservePlatformNullability))>"
        case .star:
            "*"
        }
    }

    private func applyNullability(_ encoded: String, nullability: Nullability) -> String {
        if nullability.erasedForMetadata == .nullable {
            return "Q<\(encoded)>"
        }
        return encoded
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
