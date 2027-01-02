extension DataFlowSemaPhase {

    func registerSyntheticPrimitiveCompanionAnchors(
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let kotlinPkg = ensurePackage(path: ["kotlin"], symbols: symbols, interner: interner)
        for name in ["Byte", "Long", "Short"] {
            let primitiveSymbol = ensureClassSymbol(
                named: name,
                in: kotlinPkg,
                symbols: symbols,
                interner: interner
            )
            if let kotlinPkgSymbol = symbols.lookup(fqName: kotlinPkg) {
                symbols.setParentSymbol(kotlinPkgSymbol, for: primitiveSymbol)
            }
            ensureSyntheticPrimitiveCompanionSymbol(
                ownerSymbol: primitiveSymbol,
                symbols: symbols,
                interner: interner
            )
        }
    }

    // Kotlin Boolean is represented by a primitive TypeID, not a source-defined class.
    // Register its real intrinsic operators as ordinary typed nominal candidates.
    func registerSyntheticBooleanOperators(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinPkg: [InternedString]
    ) {
        let booleanSymbol = ensureClassSymbol(named: "Boolean", in: kotlinPkg, symbols: symbols, interner: interner)
        let ownerFQName = kotlinPkg + [interner.intern("Boolean")]
        registerSyntheticFunctionStub(
            named: "not",
            ownerFQName: ownerFQName,
            parentSymbol: booleanSymbol,
            receiverType: types.booleanType,
            parameters: [],
            returnType: types.booleanType,
            externalLinkName: "kk_op_not",
            flags: [.synthetic, .operatorFunction, .compilerDefinedMember],
            matchReturnType: true,
            types: types,
            symbols: symbols,
            interner: interner
        )
        for (name, link) in [("and", "kk_bitwise_and"), ("or", "kk_bitwise_or"), ("xor", "kk_bitwise_xor")] {
            registerSyntheticFunctionStub(
                named: name,
                ownerFQName: ownerFQName,
                parentSymbol: booleanSymbol,
                receiverType: types.booleanType,
                parameters: [("other", types.booleanType, false, false)],
                returnType: types.booleanType,
                externalLinkName: link,
                flags: [.synthetic, .infixFunction, .compilerDefinedMember],
                matchReturnType: true,
                types: types,
                symbols: symbols,
                interner: interner
            )
        }
    }

    func registerSyntheticCharArithmetic(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinPkg: [InternedString]
    ) {
        let owner = ensureClassSymbol(named: "Char", in: kotlinPkg, symbols: symbols, interner: interner)
        types.charClassSymbol = owner
        if let kotlinSymbol = symbols.lookup(fqName: kotlinPkg) {
            symbols.setParentSymbol(kotlinSymbol, for: owner)
        }
        _ = ensureStringCompanionSymbol(ownerSymbol: owner, symbols: symbols, interner: interner)

        for (name, operand, result, link) in [
            ("plus", types.intType, types.charType, "kk_op_add"),
            ("minus", types.intType, types.charType, "kk_op_sub"),
            ("minus", types.charType, types.intType, "kk_op_sub"),
        ] {
            registerSyntheticFunctionStub(
                named: name,
                ownerFQName: kotlinPkg + [interner.intern("Char")],
                parentSymbol: owner,
                receiverType: types.charType,
                parameters: [(name: "other", type: operand, hasDefault: false, isVararg: false)],
                returnType: result,
                externalLinkName: link,
                flags: [.synthetic, .operatorFunction, .compilerDefinedMember],
                matchReturnType: true,
                types: types,
                symbols: symbols,
                interner: interner
            )
        }
    }

    private struct BootstrapPrimitiveMemberContract {
        let ownerName: String
        let receiverType: TypeID
        let name: String
        let returnType: TypeID
        let link: String
    }

    private func deprecatedNarrowCharConversionContracts(types: TypeSystem) -> [BootstrapPrimitiveMemberContract] {
        [("Byte", types.byteType), ("Short", types.shortType)].map { owner, receiver in
            BootstrapPrimitiveMemberContract(
                ownerName: owner, receiverType: receiver, name: "toChar",
                returnType: types.charType, link: "kk_int_to_char"
            )
        }
    }

    private func matchesAuthoredPrimitiveMember(
        _ symbol: SymbolID, contract: BootstrapPrimitiveMemberContract,
        symbols: SymbolTable, interner: StringInterner
    ) -> Bool {
        guard let info = symbols.symbol(symbol), info.kind == .function, info.visibility == .public,
              info.fqName == [interner.intern("kotlin"), interner.intern(contract.name)],
              !symbols.isSyntheticStubSymbol(symbol),
              let signature = symbols.functionSignature(for: symbol),
              signature.receiverType == contract.receiverType,
              signature.parameterTypes.isEmpty, signature.returnType == contract.returnType,
              signature.typeParameterSymbols.isEmpty, signature.contextReceiverTypes.isEmpty,
              signature.contextParameterTypes.isEmpty, !signature.isSuspend
        else { return false }
        // The authored deprecated member is a Kotlin language contract, not
        // an arbitrary stdlib extension with the same spelling and shape.
        // Keep the genuine declaration's metadata rather than substituting
        // the bootstrap annotation payload or external link.
        let annotations = symbols.annotations(for: symbol)
        return annotations.contains { KnownCompilerAnnotation.deprecated.matches($0.annotationFQName) }
            && annotations.contains { KnownCompilerAnnotation.deprecatedSinceKotlin.matches($0.annotationFQName) }
    }

    private func markAuthoredPrimitiveMemberAuthority(_ symbol: SymbolID, symbols: SymbolTable) {
        // The compiler-owned signature supplies ordinary member lookup
        // authority, not a new lexical owner. Preserve the actual package
        // parent, FQName, body/ABI link and annotations for code generation.
        symbols.insertFlags(.compilerDefinedMember, for: symbol)
    }

    enum MarkedPrimitiveMemberOrigin {
        case authoredBundledSource
        case validatedOwnStdlibImport
    }

    /// Adopt the explicit source/metadata declaration contract, preserving its
    /// actual package FQName and link. Callers must establish authored bundled
    /// or validated imported stdlib origin before entering this function.
    func adoptMarkedPrimitiveMemberAuthority(
        _ symbol: SymbolID, signature: FunctionSignature,
        origin: MarkedPrimitiveMemberOrigin,
        annotations: [MetadataAnnotationRecord], externalLinkName: String?,
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        let markers = annotations.filter {
            $0.annotationFQName == KnownCompilerAnnotation.ksPrimitiveMember.qualifiedName
        }
        let links = annotations.filter {
            $0.annotationFQName == KnownCompilerAnnotation.ksSymbolName.qualifiedName
        }
        guard markers.count == 1, let marker = markers.first,
              links.count == 1, let link = links.first,
              link.arguments.count == 1, link.useSiteTarget == nil,
              let argument = link.arguments.first,
              marker.arguments.isEmpty, marker.useSiteTarget == nil,
              let info = symbols.symbol(symbol), info.kind == .function, info.visibility == .public,
              info.fqName.count == 2, info.fqName.first == interner.intern("kotlin"),
              info.flags.intersection([.memberExtension, .localFunction]).isEmpty,
              let receiver = signature.receiverType, case .primitive(_, .nonNull) = types.kind(of: receiver),
              case .primitive(_, .nonNull) = types.kind(of: signature.returnType),
              signature.parameterTypes.isEmpty, signature.typeParameterSymbols.isEmpty,
              signature.classTypeParameterCount == 0, signature.contextReceiverTypes.isEmpty,
              signature.contextParameterTypes.isEmpty, !signature.isSuspend, !signature.canThrow,
              let externalLinkName, !externalLinkName.isEmpty,
              Self.annotationStringArgumentValue(argument) == externalLinkName
        else { return }
        switch origin {
        case .authoredBundledSource:
            // Preserve the producer's original authored-source condition.
            guard !info.flags.contains(.synthetic) else { return }
        case .validatedOwnStdlibImport:
            // Every compiled metadata shell is represented as synthetic by the
            // importer. Distinguish that representation from a synthetic
            // source stub only after the caller established artifact authority.
            guard info.declSite == nil, info.flags.contains(.importedLibrary)
            else { return }
        }
        markAuthoredPrimitiveMemberAuthority(symbol, symbols: symbols)
    }

    // The source header already contains the genuine body and metadata. Match
    // that exact declaration to the same primitive contract used for bootstrap,
    // without creating a second member or claiming arbitrary primitive extensions.
    func adoptBundledPrimitiveMemberIfOwned(
        _ symbol: SymbolID, receiverType: TypeID,
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        guard let contract = deprecatedNarrowCharConversionContracts(types: types)
            .first(where: { $0.receiverType == receiverType }),
            matchesAuthoredPrimitiveMember(symbol, contract: contract, symbols: symbols, interner: interner)
        else { return }
        markAuthoredPrimitiveMemberAuthority(symbol, symbols: symbols)
    }

    // Numbers.kt owns these deprecated declarations whenever its source or
    // compiled stdlib metadata is present. Bare compilation still has the
    // Kotlin primitive members, including their source availability contract.
    func registerBootstrapDeprecatedNarrowCharConversions(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinPkg: [InternedString],
        sourceIndex: BundledDeclarationIndex
    ) {
        let annotations = [
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.Deprecated",
                arguments: [
                    "\"Direct conversion to Char is deprecated. Use toInt().toChar() or Char constructor instead.\"",
                    "ReplaceWith(\"this.toInt().toChar()\")",
                ]
            ),
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.DeprecatedSinceKotlin",
                arguments: ["warningSince = \"1.5\"", "errorSince = \"2.3\""]
            ),
        ]
        for contract in deprecatedNarrowCharConversionContracts(types: types) {
            let ownerFQName = kotlinPkg + [interner.intern(contract.ownerName)]
            let name = interner.intern(contract.name)
            guard !sourceIndex.containsSourceTopLevelFunctionExtension(
                ownerFQName: ownerFQName, name: name, arity: 0
            ) else { continue }
            if let imported = symbols.lookupAll(fqName: kotlinPkg + [name]).first(where: {
                symbols.isImportedStdlibSymbol($0)
                    && matchesAuthoredPrimitiveMember($0, contract: contract, symbols: symbols, interner: interner)
            }) {
                markAuthoredPrimitiveMemberAuthority(imported, symbols: symbols)
                continue
            }
            let owner = ensureClassSymbol(named: contract.ownerName, in: kotlinPkg, symbols: symbols, interner: interner)
            registerSyntheticFunctionStub(
                named: contract.name,
                ownerFQName: ownerFQName,
                parentSymbol: owner,
                receiverType: contract.receiverType,
                parameters: [],
                returnType: contract.returnType,
                externalLinkName: contract.link,
                annotations: annotations,
                flags: [.synthetic, .compilerDefinedMember],
                matchReturnType: true,
                types: types,
                symbols: symbols,
                interner: interner
            )
        }
    }

    func registerSyntheticArithmeticOperators(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinPkg: [InternedString]
    ) {
        // Kotlin defines these as nominal primitive members. Keep older
        // package-level conversion adapters for their existing callers.
        typealias PrimitiveConversion = (String, TypeID, String)
        // Narrow signed floating conversions already have ordinary
        // source-backed Native declarations and bootstrap adapters (Double's
        // narrowing bootstrap is nominal). Do not shadow them here.
        let conversions: [(String, TypeID, [PrimitiveConversion])] = [
            ("Byte", types.byteType, [
                ("toByte", types.byteType, "kk_primitive_identity"),
                ("toShort", types.shortType, "kk_primitive_identity"),
                ("toInt", types.intType, "kk_primitive_identity"),
                ("toLong", types.longType, "kk_primitive_identity"),
            ]),
            ("Short", types.shortType, [
                ("toShort", types.shortType, "kk_primitive_identity"),
                ("toInt", types.intType, "kk_primitive_identity"),
                ("toLong", types.longType, "kk_primitive_identity"),
            ]),
            ("Char", types.charType, [("toChar", types.charType, "kk_primitive_identity")]),
            ("Int", types.intType, [("toInt", types.intType, "kk_primitive_identity")]),
            ("Long", types.longType, [("toLong", types.longType, "kk_primitive_identity")]),
            ("Float", types.floatType, [
                ("toInt", types.intType, "__kk_float_to_int"),
                ("toLong", types.longType, "__kk_float_to_long"),
                ("toDouble", types.doubleType, "__kk_float_to_double_bits"),
                ("toFloat", types.floatType, "kk_primitive_identity"),
            ]),
            ("Double", types.doubleType, [
                ("toInt", types.intType, "__kk_double_to_int"),
                ("toLong", types.longType, "__kk_double_to_long"),
                ("toDouble", types.doubleType, "kk_primitive_identity"),
            ]),
        ]
        let unsignedIdentities: [(String, TypeID)] = [
            ("UByte", types.ubyteType), ("UShort", types.ushortType),
            ("UInt", types.uintType), ("ULong", types.ulongType),
        ]
        let unsignedConversions: [(String, TypeID, [PrimitiveConversion])] = unsignedIdentities.map { name, receiver in
            (name, receiver, [("to\(name)", receiver, "kk_primitive_identity")])
        }
        for (name, receiver, members) in conversions + unsignedConversions {
            let owner = ensureClassSymbol(named: name, in: kotlinPkg, symbols: symbols, interner: interner)
            for (conversion, result, link) in members {
                registerSyntheticFunctionStub(
                    named: conversion,
                    ownerFQName: kotlinPkg + [interner.intern(name)],
                    parentSymbol: owner,
                    receiverType: receiver,
                    parameters: [],
                    returnType: result,
                    externalLinkName: link,
                    flags: [.synthetic, .compilerDefinedMember],
                    matchReturnType: true,
                    types: types,
                    symbols: symbols,
                    interner: interner
                )
            }
        }
        let signedTypes: [(String, TypeID)] = [
            ("Byte", types.byteType), ("Short", types.shortType), ("Int", types.intType),
            ("Long", types.longType), ("Float", types.floatType), ("Double", types.doubleType),
        ]
        let unsignedTypes: [(String, TypeID)] = [
            ("UByte", types.ubyteType), ("UShort", types.ushortType),
            ("UInt", types.uintType), ("ULong", types.ulongType),
        ]
        // Signed and unsigned wrapping arithmetic share the same low-bit
        // operations. The declared result type supplies the narrowing width.
        typealias Operation = (String, String, String?, String?, Bool)
        let wrappingOperations: [Operation] = [
            ("plus", "kk_op_add", "kk_op_fadd", "kk_op_dadd", false),
            ("minus", "kk_op_sub", "kk_op_fsub", "kk_op_dsub", false),
            ("times", "kk_op_mul", "kk_op_fmul", "kk_op_dmul", false),
        ]
        let signedOperations = wrappingOperations + [
            ("div", "kk_op_div", "kk_op_fdiv", "kk_op_ddiv", true),
            ("rem", "kk_op_mod", "kk_op_fmod", "kk_op_dmod", true),
        ]
        let unsignedOperations = wrappingOperations + [
            ("div", "kk_op_udiv", nil, nil, true),
            ("rem", "kk_op_urem", nil, nil, true),
        ]
        for (arithmeticTypes, supportedOperations) in [(signedTypes, signedOperations), (unsignedTypes, unsignedOperations)] {
            for (receiverIndex, (name, receiver)) in arithmeticTypes.enumerated() {
                let owner = ensureClassSymbol(named: name, in: kotlinPkg, symbols: symbols, interner: interner)
                for (operandIndex, (_, operand)) in arithmeticTypes.enumerated() {
                    let (_, result) = arithmeticTypes[max(2, receiverIndex, operandIndex)]
                    let isFloatingResult = result == types.floatType || result == types.doubleType
                    for (operation, integralLink, floatLink, doubleLink, integralCanThrow) in supportedOperations {
                        let floatingLink = result == types.doubleType ? doubleLink : result == types.floatType ? floatLink : nil
                        registerSyntheticFunctionStub(
                            named: operation,
                            ownerFQName: kotlinPkg + [interner.intern(name)],
                            parentSymbol: owner,
                            receiverType: receiver,
                            parameters: [(name: "other", type: operand, hasDefault: false, isVararg: false)],
                            returnType: result,
                            externalLinkName: floatingLink ?? integralLink,
                            flags: [.synthetic, .operatorFunction, .compilerDefinedMember],
                            canThrow: integralCanThrow && !isFloatingResult,
                            matchReturnType: true,
                            types: types,
                            symbols: symbols,
                            interner: interner
                        )
                    }
                }
            }
        }
    }

    func registerSyntheticIntegralBitwiseOperators(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinPkg: [InternedString]
    ) {
        let owners = [
            ("Int", types.intType), ("Long", types.longType),
            ("UInt", types.uintType), ("ULong", types.ulongType),
            ("UByte", types.ubyteType), ("UShort", types.ushortType),
        ]
        let operations: [(String, String, Bool)] = [
            ("inv", "kk_op_inv", false),
            ("and", "kk_bitwise_and", true),
            ("or", "kk_bitwise_or", true),
            ("xor", "kk_bitwise_xor", true),
        ]
        for (name, type) in owners {
            let owner = ensureClassSymbol(named: name, in: kotlinPkg, symbols: symbols, interner: interner)
            for (operation, link, takesOperand) in operations {
                registerSyntheticFunctionStub(
                    named: operation,
                    ownerFQName: kotlinPkg + [interner.intern(name)],
                    parentSymbol: owner,
                    receiverType: type,
                    parameters: takesOperand ? [(name: "other", type: type, hasDefault: false, isVararg: false)] : [],
                    returnType: type,
                    externalLinkName: link,
                    flags: takesOperand ? [.synthetic, .infixFunction, .compilerDefinedMember] : [.synthetic, .compilerDefinedMember],
                    matchReturnType: true,
                    types: types,
                    symbols: symbols,
                    interner: interner
                )
            }
        }
    }

    func registerSyntheticIntegralShifts(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinPkg: [InternedString]
    ) {
        let shifts = [("shl", "kk_op_shl"), ("shr", "kk_op_shr")]
        for (name, type, isSigned) in [
            ("Int", types.intType, true), ("Long", types.longType, true),
            ("UInt", types.uintType, false), ("ULong", types.ulongType, false),
        ] {
            let memberShifts = isSigned ? shifts + [("ushr", "kk_op_ushr")] : shifts
            let owner = ensureClassSymbol(named: name, in: kotlinPkg, symbols: symbols, interner: interner)
            for (shift, link) in memberShifts {
                registerSyntheticFunctionStub(
                    named: shift,
                    ownerFQName: kotlinPkg + [interner.intern(name)],
                    parentSymbol: owner,
                    receiverType: type,
                    parameters: [(name: "bitCount", type: types.intType, hasDefault: false, isVararg: false)],
                    returnType: type,
                    externalLinkName: link,
                    flags: [.synthetic, .infixFunction, .compilerDefinedMember],
                    matchReturnType: true,
                    types: types,
                    symbols: symbols,
                    interner: interner
                )
            }
        }
    }

    func setupPrimitiveComparableImplementations(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        comparableSymbol: SymbolID
    ) {
        let kotlinPkg = [interner.intern("kotlin")]

        let primitiveTypeNames = ["Byte", "Short", "Int", "Long", "Double", "Float", "Char", "Boolean", "UInt", "ULong", "UByte", "UShort"]

        for typeName in primitiveTypeNames {
            let primitiveSymbol = ensureClassSymbol(named: typeName, in: kotlinPkg, symbols: symbols, interner: interner)

            let primitiveType = types.make(.classType(ClassType(
                classSymbol: primitiveSymbol,
                args: [],
                nullability: .nonNull
            )))

            symbols.setDirectSupertypes([comparableSymbol], for: primitiveSymbol)
            types.setNominalDirectSupertypes([comparableSymbol], for: primitiveSymbol)
            symbols.setSupertypeTypeArgs([.in(primitiveType)], for: primitiveSymbol, supertype: comparableSymbol)
            types.setNominalSupertypeTypeArgs([.in(primitiveType)], for: primitiveSymbol, supertype: comparableSymbol)

            if typeName == "Double" || typeName == "Float" || typeName == "Int" || typeName == "UByte" || typeName == "UInt" || typeName == "ULong" || typeName == "UShort" {
                ensureSyntheticPrimitiveCompanionSymbol(
                    ownerSymbol: primitiveSymbol,
                    symbols: symbols,
                    interner: interner
                )
            }
        }
    }

    private func ensureSyntheticPrimitiveCompanionSymbol(
        ownerSymbol: SymbolID,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        // Primitive registration has always left an existing mapping intact.
        guard symbols.companionObjectSymbol(for: ownerSymbol) == nil else { return }
        _ = ensureSyntheticCompanionSymbol(
            ownerSymbol: ownerSymbol, symbols: symbols, interner: interner
        )
    }
}

// KSP-697/KSP-700: compiler-side Comparable residuals.
//
// The nominal Comparable<in T> declaration, including `compareTo` itself, is
// bundled Kotlin source (Stdlib/kotlin/Comparable.kt, KSP-797); the interface
// lookup below is a `--no-stdlib`/precompiled-metadata fallback only. What
// remains here permanently (c) is compiler-metadata wiring with no Kotlin
// source equivalent: making the primitive types (Int, Double, ...) implement
// Comparable<Self> at the symbol-table level
// (setupPrimitiveComparableImplementations, HeaderHelpers+SyntheticComparableHelpers.swift —
// Int/Double/etc. are compiler intrinsics, not classes with a declarable supertype list).
// Range interface bounds are declared in bundled Kotlin source (KSP-714).
extension DataFlowSemaPhase {
    func registerSyntheticComparableStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let kotlinPkg: [InternedString] = [interner.intern("kotlin")]
        if symbols.lookup(fqName: kotlinPkg) == nil {
            _ = symbols.define(
                kind: .package,
                name: interner.intern("kotlin"),
                fqName: kotlinPkg,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        let comparableName = interner.intern("Comparable")
        let comparableFQName = kotlinPkg + [comparableName]
        let comparableSymbol: SymbolID = if let existing = symbols.lookup(fqName: comparableFQName) {
            existing
        } else {
            symbols.define(
                kind: .interface,
                name: comparableName,
                fqName: comparableFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        types.comparableInterfaceSymbol = comparableSymbol
        types.setNominalTypeParameterVariances([.in], for: comparableSymbol)

        setupPrimitiveComparableImplementations(
            symbols: symbols,
            types: types,
            interner: interner,
            comparableSymbol: comparableSymbol
        )
    }
}

extension DataFlowSemaPhase {
    func registerSyntheticConstructor(
        ownerSymbol: SymbolID,
        ownerType: TypeID,
        parameters: [(name: String, type: TypeID)],
        externalLinkName: String,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        guard let ownerInfo = symbols.symbol(ownerSymbol) else {
            return
        }
        let initName = interner.intern("<init>")
        let ctorFQName = ownerInfo.fqName + [initName]
        if symbols.deferWorkUntilImportedMemberMaterializes(at: ctorFQName, work: { [self] in
            registerSyntheticConstructor(
                ownerSymbol: ownerSymbol,
                ownerType: ownerType,
                parameters: parameters,
                externalLinkName: externalLinkName,
                symbols: symbols,
                interner: interner
            )
        }) {
            return
        }
        let hasMatchingConstructor = symbols.lookupAll(fqName: ctorFQName).contains { symbolID in
            guard let symbol = symbols.symbol(symbolID),
                  symbol.kind == .constructor,
                  let signature = symbols.functionSignature(for: symbolID)
            else {
                return false
            }
            return signature.parameterTypes == parameters.map(\.type)
        }
        guard !hasMatchingConstructor else {
            return
        }

        let ctorSymbol = symbols.define(
            kind: .constructor,
            name: initName,
            fqName: ctorFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(ownerSymbol, for: ctorSymbol)
        symbols.setExternalLinkName(externalLinkName, for: ctorSymbol)

        var valueParameterSymbols: [SymbolID] = []
        for parameter in parameters {
            let parameterName = interner.intern(parameter.name)
            let paramSymbol = symbols.define(
                kind: .valueParameter,
                name: parameterName,
                fqName: ctorFQName + [parameterName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(ctorSymbol, for: paramSymbol)
            valueParameterSymbols.append(paramSymbol)
        }

        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: parameters.map(\.type),
                returnType: ownerType,
                valueParameterSymbols: valueParameterSymbols,
                valueParameterHasDefaultValues: Array(repeating: false, count: valueParameterSymbols.count),
                valueParameterIsVararg: Array(repeating: false, count: valueParameterSymbols.count)
            ),
            for: ctorSymbol
        )
    }
}

extension DataFlowSemaPhase {
    func registerSyntheticExceptionStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinPkg: [InternedString],
        nativeSourceIndex: BundledDeclarationIndex
    ) {
        let nullableStringType = types.makeNullable(types.stringType)

        let runtimeExceptionSymbol = ensureClassSymbol(
            named: "RuntimeException",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
        symbols.insertFlags(.openType, for: runtimeExceptionSymbol)
        let negativeArraySizeSymbol = ensureClassSymbol(
            named: "NegativeArraySizeException",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
        symbols.setDirectSupertypes([runtimeExceptionSymbol], for: negativeArraySizeSymbol)
        types.setNominalDirectSupertypes([runtimeExceptionSymbol], for: negativeArraySizeSymbol)
        let negativeArraySizeType = types.make(.classType(ClassType(
            classSymbol: negativeArraySizeSymbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(negativeArraySizeType, for: negativeArraySizeSymbol)
        symbols.insertFlags(.openType, for: negativeArraySizeSymbol)
        // Keep the nominal anchor for checked allocation and the constructors
        // for bare/older and non-Native inputs. Native source owns only the
        // constructor shapes it actually declares.
        let owner = kotlinPkg + [interner.intern("NegativeArraySizeException")]
        let initializer = interner.intern("<init>")
        if !nativeSourceIndex.contains(ownerFQName: owner, name: initializer, arity: 0) {
            registerSyntheticConstructor(
                ownerSymbol: negativeArraySizeSymbol,
                ownerType: negativeArraySizeType,
                parameters: [],
                externalLinkName: "kk_negative_array_size_exception_new",
                symbols: symbols,
                interner: interner
            )
        }
        if !nativeSourceIndex.contains(ownerFQName: owner, name: initializer, arity: 1) {
            registerSyntheticConstructor(
                ownerSymbol: negativeArraySizeSymbol,
                ownerType: negativeArraySizeType,
                parameters: [("message", nullableStringType)],
                externalLinkName: "kk_negative_array_size_exception_new_message",
                symbols: symbols,
                interner: interner
            )
        }

    }
}

extension DataFlowSemaPhase {
    func registerSyntheticStringExtensionFunction(
        named name: String,
        externalLinkName: String,
        receiverType: TypeID,
        parameters: [(name: String, type: TypeID, hasDefault: Bool, isVararg: Bool)],
        returnType: TypeID,
        annotations: [MetadataAnnotationRecord] = [],
        flags: SymbolFlags = [.synthetic],
        packageFQName: [InternedString],
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        registerSyntheticFunctionStub(
            named: name,
            ownerFQName: packageFQName,
            parentSymbol: symbols.lookup(fqName: packageFQName),
            receiverType: receiverType,
            parameters: parameters,
            returnType: returnType,
            externalLinkName: externalLinkName,
            annotations: annotations,
            flags: flags,
            symbols: symbols,
            interner: interner
        )
    }
}

extension DataFlowSemaPhase {
    func appendSyntheticMetadataAnnotations(
        _ records: [MetadataAnnotationRecord],
        to symbol: SymbolID,
        symbols: SymbolTable
    ) {
        if symbols.deferUntilAfterImportedShellMaterializes(symbol, work: { [self] in
            appendSyntheticMetadataAnnotations(records, to: symbol, symbols: symbols)
        }) {
            return
        }
        let current = symbols.annotations(for: symbol)
        let missing = records.filter { !current.contains($0) }
        guard !missing.isEmpty else {
            return
        }
        symbols.setAnnotations(current + missing, for: symbol)
    }
}

extension DataFlowSemaPhase {
    func registerSyntheticNativeInteropStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        registerSyntheticCInteropStubs(
            symbols: symbols,
            types: types,
            interner: interner
        )
    }
}

extension DataFlowSemaPhase {
    func syntheticIteratorType(
        elementType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> TypeID {
        let iteratorFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("Iterator"),
        ]
        guard let iteratorSymbol = lookupCollectionIteratorInterface(fqName: iteratorFQName, symbols: symbols) else {
            return types.anyType
        }
        return types.make(.classType(ClassType(
            classSymbol: iteratorSymbol,
            args: [.out(elementType)],
            nullability: .nonNull
        )))
    }
}

extension DataFlowSemaPhase {
    /// ships as `@InlineOnly` (so they carry no bytecode for the JVM classpath
    /// index to import). Without them, `String.format(...)` has no companion
    /// candidate and overload resolution falls back to the `String.format`
    /// extension, coercing the `StringCompanionObject` receiver to `String`
    /// and emitting a `checkcast` that fails at runtime. The JVM backend
    func registerStringCompanionFormatMembers(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        stringClassSymbol: SymbolID
    ) {
        guard let companionSymbol = symbols.companionObjectSymbol(for: stringClassSymbol),
              let companionInfo = symbols.symbol(companionSymbol)
        else { return }

        let companionType = types.make(.classType(ClassType(
            classSymbol: companionSymbol,
            args: [],
            nullability: .nonNull
        )))

        // For a `vararg` parameter, `parameterTypes` stores the element type
        // (`Any?`); the array form is derived by callers when packing.
        registerStringCompanionFormatMember(
            companionSymbol: companionSymbol,
            companionFQName: companionInfo.fqName,
            parameterTypes: [types.stringType, types.nullableAnyType],
            valueParameterIsVararg: [false, true],
            companionType: companionType,
            symbols: symbols,
            types: types,
            interner: interner
        )
        let localeFQName = ["java", "util", "Locale"].map(interner.intern)
        guard let localeSymbol = symbols.lookupAll(fqName: localeFQName).first(where: { symbols.symbol($0)?.kind == .class }) else { return }
        let localeType = types.make(.classType(ClassType(
            classSymbol: localeSymbol,
            args: [],
            nullability: .nullable
        )))
        registerStringCompanionFormatMember(
            companionSymbol: companionSymbol,
            companionFQName: companionInfo.fqName,
            parameterTypes: [localeType, types.stringType, types.nullableAnyType],
            valueParameterIsVararg: [false, false, true],
            companionType: companionType,
            symbols: symbols,
            types: types,
            interner: interner
        )
    }

    private func registerStringCompanionFormatMember(
        companionSymbol: SymbolID,
        companionFQName: [InternedString],
        parameterTypes: [TypeID],
        valueParameterIsVararg: [Bool],
        companionType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let memberName = interner.intern("format")
        let memberFQName = companionFQName + [memberName]
        let alreadyRegistered = symbols.lookupAll(fqName: memberFQName).contains { symbolID in
            guard let signature = symbols.functionSignature(for: symbolID) else { return false }
            return signature.parameterTypes == parameterTypes && signature.returnType == types.stringType
        }
        guard !alreadyRegistered else { return }

        let memberSymbol = symbols.define(
            kind: .function,
            name: memberName,
            fqName: memberFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(companionSymbol, for: memberSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: companionType,
                parameterTypes: parameterTypes,
                returnType: types.stringType,
                valueParameterIsVararg: valueParameterIsVararg
            ),
            for: memberSymbol
        )
    }
}

extension DataFlowSemaPhase {
    func ensureStringCompanionSymbol(
        ownerSymbol: SymbolID,
        symbols: SymbolTable,
        interner: StringInterner
    ) -> [InternedString] {
        if let existingCompanion = symbols.companionObjectSymbol(for: ownerSymbol),
           let companionInfo = symbols.symbol(existingCompanion)
        {
            return companionInfo.fqName
        }

        guard let ownerInfo = symbols.symbol(ownerSymbol) else {
            return []
        }
        let companionName = interner.intern("Companion")
        let companionFQName = ownerInfo.fqName + [companionName]
        let companionSymbol = symbols.define(
            kind: .object,
            name: companionName,
            fqName: companionFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .static]
        )
        symbols.setParentSymbol(ownerSymbol, for: companionSymbol)
        symbols.setCompanionObjectSymbol(companionSymbol, for: ownerSymbol)
        return companionFQName
    }
}

extension DataFlowSemaPhase {
    func registerSyntheticStringStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        isJVMTarget: Bool = false
    ) {
        _ = ensureKotlinTextPackage(symbols: symbols, interner: interner)
        let kotlinRootPkg = ensurePackage(path: ["kotlin"], symbols: symbols, interner: interner)
        let charSequenceSymbol = symbols.lookup(
            fqName: kotlinRootPkg + [interner.intern("CharSequence")]
        ) ?? ensureInterfaceSymbol(
            named: "CharSequence",
            in: kotlinRootPkg,
            symbols: symbols,
            interner: interner
        )
        types.charSequenceInterfaceSymbol = charSequenceSymbol
        if let kotlinRootPkgSymbol = symbols.lookup(fqName: kotlinRootPkg) {
            symbols.setParentSymbol(kotlinRootPkgSymbol, for: charSequenceSymbol)
        }
        let stringClassSymbol = ensureClassSymbol(
            named: "String",
            in: kotlinRootPkg,
            symbols: symbols,
            interner: interner
        )
        if let kotlinRootPkgSymbol = symbols.lookup(fqName: kotlinRootPkg) {
            symbols.setParentSymbol(kotlinRootPkgSymbol, for: stringClassSymbol)
        }
        types.stringClassSymbol = stringClassSymbol
        symbols.setDirectSupertypes([charSequenceSymbol], for: stringClassSymbol)
        types.setNominalDirectSupertypes([charSequenceSymbol], for: stringClassSymbol)
        _ = ensureStringCompanionSymbol(
            ownerSymbol: stringClassSymbol,
            symbols: symbols,
            interner: interner
        )
        // `String.Companion.format` is synthesized only for the JVM backend, whose
        // lowering emits `java/lang/String.format`. Native/Wasm resolve it from the
        // bundled `StringFormat.kt` extension instead, so registering a body-less
        // member here would shadow that working implementation.
        if isJVMTarget {
            registerStringCompanionFormatMembers(
                symbols: symbols,
                types: types,
                interner: interner,
                stringClassSymbol: stringClassSymbol
            )
        }
    }
    /// String's non-null plus is a language member on the compiler's
    /// structural String type, not the nullable kotlin.text extension.
    func registerSyntheticStringOperators(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        guard let owner = types.stringClassSymbol,
              let declaration = symbols.symbol(owner)
        else { return }
        registerSyntheticFunctionStub(
            named: "plus", ownerFQName: declaration.fqName, parentSymbol: owner,
            receiverType: types.stringType,
            parameters: [("other", types.nullableAnyType, false, false)],
            returnType: types.stringType, externalLinkName: "__kk_string_plus",
            flags: [.synthetic, .operatorFunction, .compilerDefinedMember],
            matchReturnType: true,
            types: types, symbols: symbols, interner: interner
        )
    }

    func registerBootstrapStringComparison(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        guard let stringClass = types.stringClassSymbol,
              let owner = symbols.symbol(stringClass)
        else { return }
        // Bootstrap Native/Wasm when no stdlib source or archive supplies
        // this operator. JVM uses its own declarations and emit path.
        registerSyntheticFunctionStub(
            named: "compareTo", ownerFQName: owner.fqName, parentSymbol: stringClass,
            receiverType: types.stringType,
            parameters: [("other", types.stringType, false, false)],
            returnType: types.intType, externalLinkName: "__kk_string_compareTo_member",
            flags: [.synthetic, .operatorFunction],
            types: types, symbols: symbols, interner: interner
        )
    }

    /// A scoped compilation may supply unrelated bundled source but omit
    /// the canonical String operator. Check actual headers before restoring
    /// the existing ordinary bootstrap declaration, never an unbound result.
    func registerMissingPartialSourceStringComparison(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        bundledIndex: BundledDeclarationIndex, sourceManager: SourceManager
    ) {
        let names = KnownCompilerNames(interner: interner)
        guard let stringClass = types.stringClassSymbol,
              let owner = symbols.symbol(stringClass), owner.kind == .class
        else { return }

        // The registration helper can update an existing signature's
        // external link. Never call it for an existing matching nominal slot.
        guard !symbols.lookupAll(fqName: owner.fqName + [names.compareTo]).contains(where: { candidate in
            guard let signature = symbols.functionSignature(for: candidate) else { return false }
            return signature.receiverType == types.stringType
                && signature.parameterTypes == [types.stringType]
        }) else { return }

        let hasCanonicalExtension = symbols.lookupAll(fqName: names.kotlinTextPackage + [names.compareTo])
            .contains { candidate in
                guard let declaration = symbols.symbol(candidate), declaration.kind == .function,
                      !symbols.isSyntheticStubSymbol(candidate),
                      symbols.isImportedStdlibSymbol(candidate)
                          || declaration.declSite.map({
                              sourceManager.hasBundledDeclarationAuthority(for: $0.start.file)
                          }) == true,
                      let signature = symbols.functionSignature(for: candidate)
                else { return false }
                return signature.receiverType == types.stringType
                    && signature.parameterTypes == [types.stringType]
                    && signature.returnType == types.intType
                    && signature.typeParameterSymbols.isEmpty
                    && signature.contextReceiverTypes.isEmpty
                    && signature.contextParameterTypes.isEmpty
                    && !signature.isSuspend
                    && !signature.valueParameterIsVararg.contains(true)
            }
        // The coarse index cannot prove canonical ownership, but its
        // absence conservatively avoids an ambiguous same-arity overlap.
        guard !hasCanonicalExtension,
              !bundledIndex.contains(ownerFQName: owner.fqName, name: names.compareTo, arity: 1)
        else { return }
        registerBootstrapStringComparison(symbols: symbols, types: types, interner: interner)
    }

    private func ensureKotlinTextPackage(
        symbols: SymbolTable,
        interner: StringInterner
    ) -> [InternedString] {
        let kotlinTextPkg: [InternedString] = [interner.intern("kotlin"), interner.intern("text")]
        if symbols.lookup(fqName: kotlinTextPkg) == nil {
            _ = symbols.define(
                kind: .package,
                name: interner.intern("text"),
                fqName: kotlinTextPkg,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }
        return kotlinTextPkg
    }
}

extension DataFlowSemaPhase {
    /// Use the ordinary interface-header owner namespace on a binder
    /// collision, while preserving the historical bare spelling otherwise.
    /// Call only when the interface has no registered nominal binder.
    func defineSyntheticInterfaceTypeParameter(
        named name: String,
        owner: SymbolID,
        ownerFQName: [InternedString],
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID {
        let parameterName = interner.intern(name)
        let legacyFQName = ownerFQName + [parameterName]
        let fqName = symbols.lookupAll(fqName: legacyFQName).isEmpty
            ? legacyFQName
            : ownerFQName + [interner.intern("$iface\(owner.rawValue)"), parameterName]
        return symbols.define(
            kind: .typeParameter, name: parameterName, fqName: fqName,
            declSite: nil, visibility: .private, flags: []
        )
    }

    func ensureSyntheticTypeParameterSymbol(
        named name: String,
        in ownerFQName: [InternedString],
        flags: SymbolFlags = [],
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID {
        let internedName = interner.intern(name)
        let fqName = ownerFQName + [internedName]
        if let existing = symbols.lookup(fqName: fqName) {
            return existing
        }

        return symbols.define(
            kind: .typeParameter,
            name: internedName,
            fqName: fqName,
            declSite: nil,
            visibility: .private,
            flags: flags
        )
    }
}
