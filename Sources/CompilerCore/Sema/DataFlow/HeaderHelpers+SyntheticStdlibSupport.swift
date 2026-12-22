extension DataFlowSemaPhase {
    func registerAtomicNativePtrSurface(
        packageFQName: [InternedString],
        packageSymbol: SymbolID?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let classSymbol = ensureClassSymbol(
            named: "AtomicNativePtr",
            in: packageFQName,
            symbols: symbols,
            interner: interner
        )
        if let packageSymbol {
            symbols.setParentSymbol(packageSymbol, for: classSymbol)
        }
        let ownerType = types.make(.classType(ClassType(
            classSymbol: classSymbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(ownerType, for: classSymbol)

        // The constructor and field live in bundled Kotlin source. A
        // synthetic constructor here has no body or runtime link name and
        // emits a reference to the undefined `AtomicNativePtr` symbol.
        // Receiver operations are source-backed extensions in
        // `Stdlib/kotlin/concurrent/atomics/AtomicNativePtr/`; synthetic member
        // stubs would also emit unresolved bare-symbol calls.
    }
}

extension DataFlowSemaPhase {

    func ensureAtomicMemoryOrderEnum(
        in pkg: [InternedString],
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID {
        let name = interner.intern("MemoryOrder")
        let fqName = pkg + [name]
        if let existing = symbols.lookup(fqName: fqName) {
            return existing
        }
        let symbol = symbols.define(
            kind: .enumClass,
            name: name,
            fqName: fqName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        if let pkgSymbol = symbols.lookup(fqName: pkg), pkgSymbol != .invalid {
            symbols.setParentSymbol(pkgSymbol, for: symbol)
        }

        let entries = [
            "RELAXED",
            "ACQUIRE",
            "RELEASE",
            "ACQUIRE_RELEASE",
            "SEQUENTIALLY_CONSISTENT",
        ]
        for entry in entries {
            let entryName = interner.intern(entry)
            let entryFQName = fqName + [entryName]
            if symbols.lookup(fqName: entryFQName) != nil {
                continue
            }
            let entrySymbol = symbols.define(
                kind: .field,
                name: entryName,
                fqName: entryFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(symbol, for: entrySymbol)
        }
        return symbol
    }

    func setAtomicEnumEntryTypes(
        enumSymbol: SymbolID,
        enumType: TypeID,
        symbols: SymbolTable
    ) {
        guard symbols.symbol(enumSymbol) != nil else { return }
        let children = symbols.declaredChildren(of: enumSymbol)
        for child in children {
            guard let childSym = symbols.symbol(child),
                  childSym.kind == .field
            else {
                continue
            }
            if symbols.deferUntilAfterImportedShellMaterializes(child, work: {
                if symbols.propertyType(for: child) == nil {
                    symbols.setPropertyType(enumType, for: child)
                }
            }) {
                continue
            }
            if symbols.propertyType(for: child) == nil {
                symbols.setPropertyType(enumType, for: child)
            }
        }
    }
}

/// Residual compiler/runtime support for kotlin.time.Clock (STDLIB-TIME-086).
///
/// `Clock` and the public `Clock.System.now()` API are source-backed. This
/// residual file retains only the interface shell and the Companion anchor
/// required by source loading. `Clock` is user-implementable, so `now()` must
/// remain an interface member for virtual dispatch to work.
///
/// `Clock.System` is declared by the bundled source itself as
/// `object System : Clock` in Stdlib/kotlin/time/Clock/Clock.kt, so it gets a
/// real itable entry for `now()` and needs no synthetic anchor here.
///
/// kotlin.time.Instant itself is registered by
/// HeaderHelpers+SyntheticInstantStubs.swift; this file only re-resolves the
/// existing Instant symbol to use as the return type of Clock.now().
extension DataFlowSemaPhase {
    func registerSyntheticClockStubs(
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let kotlinTimePkg = ensurePackage(
            path: ["kotlin", "time"],
            symbols: symbols,
            interner: interner
        )

        _ = ensureClassSymbol(
            named: "Instant",
            in: kotlinTimePkg,
            symbols: symbols,
            interner: interner
        )

        let clockSymbol = ensureInterfaceSymbol(
            named: "Clock",
            in: kotlinTimePkg,
            symbols: symbols,
            interner: interner
        )
        _ = ensureSyntheticCompanionSymbol(
            ownerSymbol: clockSymbol,
            symbols: symbols,
            interner: interner
        )
    }

}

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
        let operations: [(String, String, SymbolFlags, Bool)] = [
            ("not", "kk_op_not", .operatorFunction, false),
            ("and", "kk_bitwise_and", .infixFunction, true),
            ("or", "kk_bitwise_or", .infixFunction, true),
            ("xor", "kk_bitwise_xor", .infixFunction, true),
        ]
        for (name, externalLinkName, fixity, takesOperand) in operations {
            registerSyntheticFunctionStub(
                named: name,
                ownerFQName: kotlinPkg + [interner.intern("Boolean")],
                parentSymbol: booleanSymbol,
                receiverType: types.booleanType,
                parameters: takesOperand ? [(name: "other", type: types.booleanType, hasDefault: false, isVararg: false)] : [],
                returnType: types.booleanType,
                externalLinkName: externalLinkName,
                flags: [.synthetic, fixity, .compilerDefinedMember],
                matchReturnType: true,
                requireSyntheticOrNoDeclSiteForExisting: true,
                existingFlagsToInsert: [.compilerDefinedMember],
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
                requireSyntheticOrNoDeclSiteForExisting: true,
                existingFlagsToInsert: [.compilerDefinedMember],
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
        let narrowSigned: [PrimitiveConversion] = [
            ("toFloat", types.floatType, "kk_int_to_float"),
            ("toDouble", types.doubleType, "kk_int_to_double_bits"),
        ]
        let conversions: [(String, TypeID, [PrimitiveConversion])] = [
            ("Byte", types.byteType, narrowSigned + [("toByte", types.byteType, "kk_primitive_identity")]),
            ("Short", types.shortType, narrowSigned + [("toShort", types.shortType, "kk_primitive_identity")]),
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
                ("toFloat", types.floatType, "kk_double_to_float"),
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
                    requireSyntheticOrNoDeclSiteForExisting: true,
                    existingFlagsToInsert: [.compilerDefinedMember],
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
                            requireSyntheticOrNoDeclSiteForExisting: true,
                            existingFlagsToInsert: [.compilerDefinedMember],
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
                    requireSyntheticOrNoDeclSiteForExisting: true,
                    existingFlagsToInsert: [.compilerDefinedMember],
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
                    requireSyntheticOrNoDeclSiteForExisting: true,
                    existingFlagsToInsert: [.compilerDefinedMember],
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
        if symbols.companionObjectSymbol(for: ownerSymbol) != nil {
            return
        }
        guard let ownerInfo = symbols.symbol(ownerSymbol) else {
            return
        }
        let companionName = interner.intern("Companion")
        let companionFQName = ownerInfo.fqName + [companionName]
        if let existing = symbols.lookupAll(fqName: companionFQName).first(where: { symbolID in
            guard let symbol = symbols.symbol(symbolID) else { return false }
            return symbol.kind == .object || symbol.kind == .class || symbol.kind == .interface
        }) {
            symbols.setParentSymbol(ownerSymbol, for: existing)
            symbols.setCompanionObjectSymbol(existing, for: ownerSymbol)
            return
        }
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
    func registerSyntheticCoroutineIntrinsicsStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let kotlinPkg: [InternedString] = [interner.intern("kotlin")]
        let kotlinCoroutinesPkg = ensureSyntheticCoroutinePackage(
            kotlinPkg + [interner.intern("coroutines")],
            symbols: symbols,
            interner: interner
        )
        let intrinsicsPkg = ensureSyntheticCoroutinePackage(
            kotlinCoroutinesPkg + [interner.intern("intrinsics")],
            symbols: symbols,
            interner: interner
        )
        let coroutineSuspendedName = interner.intern("COROUTINE_SUSPENDED")
        let hasBundledCoroutineSuspended = BundledSyntheticStubRegistration.bundledIndex.contains(
            ownerFQName: intrinsicsPkg,
            name: coroutineSuspendedName,
            arity: 0
        )
        if !hasBundledCoroutineSuspended {
            registerSyntheticCoroutineTopLevelProperty(
                named: "COROUTINE_SUSPENDED",
                packageFQName: intrinsicsPkg,
                returnType: types.anyType,
                externalLinkName: "kk_coroutine_suspended",
                symbols: symbols,
                interner: interner
            )
        }
    }
}

extension DataFlowSemaPhase {
    func registerSyntheticDurationStubs(
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let kotlinTimePkg = ensureDurationPackageHierarchy(
            symbols: symbols,
            interner: interner
        )

        _ = ensureSyntheticDurationUnitEnumClass(
            in: kotlinTimePkg,
            symbols: symbols,
            interner: interner
        )
        let durationSymbol = ensureClassSymbol(
            named: "Duration",
            in: kotlinTimePkg,
            symbols: symbols,
            interner: interner
        )
        _ = ensureSyntheticCompanionSymbol(
            ownerSymbol: durationSymbol,
            symbols: symbols,
            interner: interner
        )
    }

    private func ensureSyntheticDurationUnitEnumClass(
        in packageFQName: [InternedString],
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID {
        let enumName = interner.intern("DurationUnit")
        let enumFQName = packageFQName + [enumName]
        let enumSymbol: SymbolID
        if let existing = symbols.lookup(fqName: enumFQName) {
            enumSymbol = existing
            if let packageSymbol = symbols.lookup(fqName: packageFQName), packageSymbol != .invalid {
                symbols.setParentSymbol(packageSymbol, for: existing)
            }
        } else {
            let symbol = symbols.define(
                kind: .enumClass,
                name: enumName,
                fqName: enumFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            if let packageSymbol = symbols.lookup(fqName: packageFQName), packageSymbol != .invalid {
                symbols.setParentSymbol(packageSymbol, for: symbol)
            }
            enumSymbol = symbol
        }

        return enumSymbol
    }

    private func ensureDurationPackageHierarchy(
        symbols: SymbolTable,
        interner: StringInterner
    ) -> [InternedString] {
        let kotlinName = interner.intern("kotlin")
        let timeName = interner.intern("time")
        let kotlinFQ: [InternedString] = [kotlinName]
        if symbols.lookup(fqName: kotlinFQ) == nil {
            _ = symbols.define(
                kind: .package, name: kotlinName, fqName: kotlinFQ,
                declSite: nil, visibility: .public, flags: [.synthetic]
            )
        }
        let kotlinTimeFQ: [InternedString] = [kotlinName, timeName]
        if symbols.lookup(fqName: kotlinTimeFQ) == nil {
            _ = symbols.define(
                kind: .package, name: timeName, fqName: kotlinTimeFQ,
                declSite: nil, visibility: .public, flags: [.synthetic]
            )
        }
        return kotlinTimeFQ
    }
}

extension DataFlowSemaPhase {
    func registerSyntheticExceptionStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinPkg: [InternedString]
    ) {
        let nullableStringType = types.makeNullable(types.stringType)

        let runtimeExceptionSymbol = ensureClassSymbol(
            named: "RuntimeException",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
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
        registerSyntheticConstructor(
            ownerSymbol: negativeArraySizeSymbol,
            ownerType: negativeArraySizeType,
            parameters: [],
            externalLinkName: "kk_negative_array_size_exception_new",
            symbols: symbols,
            interner: interner
        )
        registerSyntheticConstructor(
            ownerSymbol: negativeArraySizeSymbol,
            ownerType: negativeArraySizeType,
            parameters: [("message", nullableStringType)],
            externalLinkName: "kk_negative_array_size_exception_new_message",
            symbols: symbols,
            interner: interner
        )

    }

    func registerSyntheticPlatformExceptionConstructors(
        ownerSymbol: SymbolID,
        ownerType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        includeMessageOverload: Bool,
        throwableSymbol: SymbolID? = nil,
        noArgLinkName: String = "__kk_throwable_new",
        messageLinkName: String = "__kk_throwable_new",
        messageCauseLinkName: String = "__kk_throwable_new_with_cause"
    ) {
        registerSyntheticConstructor(
            ownerSymbol: ownerSymbol,
            ownerType: ownerType,
            parameters: [],
            externalLinkName: noArgLinkName,
            symbols: symbols,
            interner: interner
        )
        if includeMessageOverload {
            registerSyntheticConstructor(
                ownerSymbol: ownerSymbol,
                ownerType: ownerType,
                parameters: [("message", types.stringType)],
                externalLinkName: messageLinkName,
                symbols: symbols,
                interner: interner
            )
        }
        if includeMessageOverload, let throwableSymbol {
            let nullableThrowableType = types.make(.classType(ClassType(
                classSymbol: throwableSymbol,
                args: [],
                nullability: .nullable
            )))
            registerSyntheticConstructor(
                ownerSymbol: ownerSymbol,
                ownerType: ownerType,
                parameters: [("message", types.stringType), ("cause", nullableThrowableType)],
                externalLinkName: messageCauseLinkName,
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
        registerSyntheticNativeIdentityHashCodeStub(
            symbols: symbols,
            types: types,
            interner: interner
        )
        registerSyntheticNativeUnhandledExceptionHookStubs(
            symbols: symbols,
            types: types,
            interner: interner
        )
        registerSyntheticNativeByteArrayAccessorStubs(
            symbols: symbols,
            types: types,
            interner: interner
        )
    }
}

extension DataFlowSemaPhase {
    func registerNativeThreadLocalAnnotationConstructor(
        packageFQName: [InternedString],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        guard let annotationSymbol = symbols.lookup(
            fqName: packageFQName + [interner.intern("ThreadLocal")]
        ) else {
            return
        }

        let annotationType = types.make(.classType(ClassType(
            classSymbol: annotationSymbol,
            args: [],
            nullability: .nonNull
        )))
        registerNativeConcurrentConstructor(
            ownerSymbol: annotationSymbol,
            ownerType: annotationType,
            parameters: [],
            defaultValues: [],
            symbols: symbols,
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
        guard let iteratorSymbol = symbols.lookup(fqName: iteratorFQName) else {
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
    func registerSyntheticStringEncodingStubs(
        context: SyntheticStringStubContext,
        includeJavaMathBigDecimal: Bool = true
    ) -> SymbolID {
        let (symbols, types, interner) = (context.symbols, context.types, context.interner)
        let charSequenceSymbol = context.charSequenceSymbol
        if includeJavaMathBigDecimal {
            let javaMathPkg = ensurePackage(
                path: ["java", "math"],
                symbols: symbols,
                interner: interner
            )
            let javaMathPkgSymbol = symbols.lookup(fqName: javaMathPkg)
            let bigDecimalSymbol = ensureClassSymbol(
                named: "BigDecimal",
                in: javaMathPkg,
                symbols: symbols,
                interner: interner
            )
            if let javaMathPkgSymbol {
                symbols.setParentSymbol(javaMathPkgSymbol, for: bigDecimalSymbol)
            }
            let bigDecimalType = types.make(.classType(ClassType(
                classSymbol: bigDecimalSymbol, args: [], nullability: .nonNull
            )))
            symbols.setPropertyType(bigDecimalType, for: bigDecimalSymbol)
        }

        let kotlinPkg: [InternedString] = [interner.intern("kotlin")]
        let stringClassSymbol = ensureClassSymbol(
            named: "String",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
        if let kotlinPkgSymbol = symbols.lookup(fqName: kotlinPkg) {
            symbols.setParentSymbol(kotlinPkgSymbol, for: stringClassSymbol)
        }
        types.stringClassSymbol = stringClassSymbol
        symbols.setDirectSupertypes([charSequenceSymbol], for: stringClassSymbol)
        types.setNominalDirectSupertypes([charSequenceSymbol], for: stringClassSymbol)

        return stringClassSymbol
    }
}

typealias SyntheticStringStubContext = (symbols: SymbolTable, types: TypeSystem, interner: StringInterner, charSequenceSymbol: SymbolID)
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
        let context: SyntheticStringStubContext = (symbols, types, interner, charSequenceSymbol)
        let stringClassSymbol = registerSyntheticStringEncodingStubs(
            context: context,
            includeJavaMathBigDecimal: !isJVMTarget
        )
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
    func ensureSyntheticTypeParameterSymbol(
        named name: String,
        in ownerFQName: [InternedString],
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
            flags: []
        )
    }
}
