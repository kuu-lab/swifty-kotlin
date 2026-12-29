
extension DataFlowSemaPhase {
    func registerSyntheticCoercionStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        nativeSourceIndex: BundledDeclarationIndex
    ) {
        let kotlinPkg: [InternedString] = [interner.intern("kotlin")]

        if let kotlinPackageSymbol = symbols.lookup(fqName: kotlinPkg) {
            let coercions = coercionRows(packageFQName: kotlinPkg, packageSymbol: kotlinPackageSymbol, symbols: symbols, interner: interner, types: types)
            let intOwner = kotlinPkg + [interner.intern("Int")]
            if !nativeSourceIndex.contains(owner: intOwner, name: interner.intern("toByte"), arity: 0) {
                coercions.fn("toByte", "kk_int_to_byte", on: types.intType, ret: types.byteType)
            }
            if !nativeSourceIndex.contains(owner: intOwner, name: interner.intern("toShort"), arity: 0) {
                coercions.fn("toShort", "kk_int_to_short", on: types.intType, ret: types.shortType)
            }
            coercions.fn("toInt", "kk_primitive_identity", on: types.intType, ret: types.intType)
            if !nativeSourceIndex.contains(owner: intOwner, name: interner.intern("toLong"), arity: 0) {
                coercions.fn("toLong", "kk_int_to_long", on: types.intType, ret: types.longType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Int")],
                name: interner.intern("toFloat"), arity: 0
            ) {
                coercions.fn("toFloat", "kk_int_to_float", on: types.intType, ret: types.floatType)
            }

            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Int")],
                name: interner.intern("toUByte"), arity: 0
            ) {
                coercions.fn("toUByte", "kk_int_to_ubyte", on: types.intType, ret: types.ubyteType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Int")],
                name: interner.intern("toUShort"), arity: 0
            ) {
                coercions.fn("toUShort", "kk_int_to_ushort", on: types.intType, ret: types.ushortType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Int")],
                name: interner.intern("toUInt"), arity: 0
            ) {
                coercions.fn("toUInt", "kk_int_to_uint", on: types.intType, ret: types.uintType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Int")],
                name: interner.intern("toULong"), arity: 0
            ) {
                coercions.fn("toULong", "kk_int_to_ulong", on: types.intType, ret: types.ulongType)
            }
            let longOwner = kotlinPkg + [interner.intern("Long")]
            if !nativeSourceIndex.contains(owner: longOwner, name: interner.intern("toByte"), arity: 0) {
                coercions.fn("toByte", "kk_long_to_byte", on: types.longType, ret: types.byteType)
            }
            if !nativeSourceIndex.contains(owner: longOwner, name: interner.intern("toShort"), arity: 0) {
                coercions.fn("toShort", "kk_long_to_short", on: types.longType, ret: types.shortType)
            }
            if !nativeSourceIndex.contains(owner: longOwner, name: interner.intern("toInt"), arity: 0) {
                coercions.fn("toInt", "kk_long_to_int", on: types.longType, ret: types.intType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Long")],
                name: interner.intern("toFloat"), arity: 0
            ) {
                coercions.fn("toFloat", "kk_long_to_float", on: types.longType, ret: types.floatType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Long")],
                name: interner.intern("toDouble"), arity: 0
            ) {
                coercions.fn("toDouble", "kk_long_to_double", on: types.longType, ret: types.doubleType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Long")],
                name: interner.intern("toUByte"), arity: 0
            ) {
                coercions.fn("toUByte", "kk_long_to_ubyte", on: types.longType, ret: types.ubyteType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Long")],
                name: interner.intern("toUShort"), arity: 0
            ) {
                coercions.fn("toUShort", "kk_long_to_ushort", on: types.longType, ret: types.ushortType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Long")],
                name: interner.intern("toUInt"), arity: 0
            ) {
                coercions.fn("toUInt", "kk_long_to_uint", on: types.longType, ret: types.uintType)
            }
            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Long")],
                name: interner.intern("toULong"), arity: 0
            ) {
                coercions.fn("toULong", "kk_long_to_ulong", on: types.longType, ret: types.ulongType)
            }

            if !nativeSourceIndex.contains(
                owner: kotlinPkg + [interner.intern("Double")],
                name: interner.intern("toFloat"), arity: 0
            ) {
                coercions.fn("toFloat", "kk_double_to_float", on: types.doubleType, ret: types.floatType)
            }

            // Authored Native declarations own these conversions when
            // present; a bare primitive has the ordinary compiler-defined
            // member instead of a package extension. Keep every raw ABI
            // link explicit, including the ULong shared truncation bridge.
            let unsignedConversions: [(String, TypeID, [(String, TypeID, String)])] = [
                ("UByte", types.ubyteType, [
                    ("toByte", types.byteType, "kk_ubyte_to_byte"),
                    ("toShort", types.shortType, "kk_ubyte_to_short"),
                    ("toInt", types.intType, "kk_ubyte_to_int"),
                    ("toLong", types.longType, "kk_ubyte_to_long"),
                    ("toFloat", types.floatType, "kk_ubyte_to_float"),
                    ("toDouble", types.doubleType, "kk_ubyte_to_double"),
                    ("toUInt", types.uintType, "kk_ubyte_to_uint"),
                    ("toULong", types.ulongType, "kk_ubyte_to_ulong"),
                    ("toUShort", types.ushortType, "kk_ubyte_to_ushort"),
                ]),
                ("UShort", types.ushortType, [
                    ("toByte", types.byteType, "kk_ushort_to_byte"),
                    ("toShort", types.shortType, "kk_ushort_to_short"),
                    ("toInt", types.intType, "kk_ushort_to_int"),
                    ("toLong", types.longType, "kk_ushort_to_long"),
                    ("toFloat", types.floatType, "kk_ushort_to_float"),
                    ("toDouble", types.doubleType, "kk_ushort_to_double"),
                    ("toUByte", types.ubyteType, "kk_ushort_to_ubyte"),
                    ("toUInt", types.uintType, "kk_ushort_to_uint"),
                    ("toULong", types.ulongType, "kk_ushort_to_ulong"),
                ]),
                ("UInt", types.uintType, [
                    ("toByte", types.byteType, "kk_uint_to_byte"),
                    ("toShort", types.shortType, "kk_uint_to_short"),
                    ("toInt", types.intType, "kk_uint_to_int"),
                    ("toLong", types.longType, "kk_uint_to_long"),
                    ("toFloat", types.floatType, "kk_uint_to_float"),
                    ("toDouble", types.doubleType, "kk_uint_to_double"),
                    ("toUByte", types.ubyteType, "kk_uint_to_ubyte"),
                    ("toUShort", types.ushortType, "kk_uint_to_ushort"),
                    ("toULong", types.ulongType, "kk_uint_to_ulong"),
                ]),
                ("ULong", types.ulongType, [
                    ("toByte", types.byteType, "kk_ulong_to_byte"),
                    ("toShort", types.shortType, "kk_ulong_to_short"),
                    ("toInt", types.intType, "kk_ulong_to_int"),
                    ("toLong", types.longType, "kk_ulong_to_long"),
                    ("toFloat", types.floatType, "kk_ulong_to_float"),
                    ("toDouble", types.doubleType, "kk_ulong_to_double"),
                    ("toUByte", types.ubyteType, "kk_ulong_to_ubyte"),
                    ("toUShort", types.ushortType, "kk_ulong_to_ushort"),
                    // KSP-1533: truncate the shared raw 64-bit representation.
                    ("toUInt", types.uintType, "kk_long_to_uint"),
                ]),
            ]
            for (ownerName, receiver, conversions) in unsignedConversions {
                let owner = kotlinPkg + [interner.intern(ownerName)]
                for (name, result, link) in conversions {
                    guard !nativeSourceIndex.contains(owner: owner, name: interner.intern(name), arity: 0) else {
                        continue
                    }
                    registerSyntheticFunctionStub(
                        named: name, ownerFQName: owner,
                        parentSymbol: ensureClassSymbol(named: ownerName, in: kotlinPkg, symbols: symbols, interner: interner),
                        receiverType: receiver, parameters: [], returnType: result,
                        externalLinkName: link, flags: [.synthetic, .compilerDefinedMember],
                        matchReturnType: true, types: types, symbols: symbols, interner: interner
                    )
                }
            }

            // KUU-938: explicit primitive receivers use the conversion path in
            // CallLowerer+LegacyMemberLikeCalls, but a bare `toX()` in an
            // extension body resolves through these kotlin.toX stubs. Share
            // the existing runtime bridges and mark representation-preserving
            // conversions for a KIR copy (there is no identity runtime symbol).
            // Byte/Short.toChar() is error-level deprecated in Kotlin 2.3;
            // leave it on the existing explicit receiver deprecation path.
            let smallIntegerConversions: [(
                name: String, link: String, receiver: TypeID, result: TypeID
            )] = [
                ("toInt", "kk_primitive_identity", types.byteType, types.intType),
                ("toLong", "kk_primitive_identity", types.byteType, types.longType),
                ("toShort", "kk_primitive_identity", types.byteType, types.shortType),
                ("toUInt", "kk_int_to_uint", types.byteType, types.uintType),
                ("toULong", "kk_int_to_ulong", types.byteType, types.ulongType),
                ("toFloat", "kk_int_to_float", types.byteType, types.floatType),
                ("toDouble", "kk_int_to_double_bits", types.byteType, types.doubleType),
                ("toUByte", "kk_int_to_ubyte", types.byteType, types.ubyteType),
                ("toUShort", "kk_int_to_ushort", types.byteType, types.ushortType),
                ("toByte", "kk_int_to_byte", types.shortType, types.byteType),
                ("toInt", "kk_primitive_identity", types.shortType, types.intType),
                ("toLong", "kk_primitive_identity", types.shortType, types.longType),
                ("toUInt", "kk_int_to_uint", types.shortType, types.uintType),
                ("toULong", "kk_int_to_ulong", types.shortType, types.ulongType),
                ("toFloat", "kk_int_to_float", types.shortType, types.floatType),
                ("toDouble", "kk_int_to_double_bits", types.shortType, types.doubleType),
                ("toUByte", "kk_int_to_ubyte", types.shortType, types.ubyteType),
                ("toUShort", "kk_int_to_ushort", types.shortType, types.ushortType),
            ]
            let byteOwner = kotlinPkg + [interner.intern("Byte")]
            let shortOwner = kotlinPkg + [interner.intern("Short")]
            for stub in smallIntegerConversions {
                // The identity rows retain their compiler-provided copy semantics.
                if stub.link != "kk_primitive_identity" {
                    let owner = stub.receiver == types.byteType ? byteOwner : shortOwner
                    if nativeSourceIndex.contains(owner: owner, name: interner.intern(stub.name), arity: 0) {
                        continue
                    }
                }
                coercions.fn(stub.name, stub.link, on: stub.receiver, ret: stub.result)
            }

            let primitiveIdentities: [(name: String, type: TypeID)] = [
                ("toByte", types.byteType),
                ("toShort", types.shortType),
                ("toLong", types.longType),
                ("toFloat", types.floatType),
                ("toDouble", types.doubleType),
                ("toChar", types.charType),
                ("toUByte", types.ubyteType),
                ("toUShort", types.ushortType),
                ("toUInt", types.uintType),
                ("toULong", types.ulongType),
            ]
            for identity in primitiveIdentities {
                coercions.fn(identity.name, "kk_primitive_identity", on: identity.type, ret: identity.type)
            }

        }

    }

    private func coercionRows(
        packageFQName: [InternedString],
        packageSymbol: SymbolID,
        symbols: SymbolTable,
        interner: StringInterner,
        types: TypeSystem
    ) -> SyntheticCoercionRows {
        SyntheticCoercionRows { name, externalLinkName, receiverType, parameters, returnType in
            self.registerSyntheticCoercionFunction(
                named: name, externalLinkName: externalLinkName, receiverType: receiverType,
                parameters: parameters, returnType: returnType, packageFQName: packageFQName,
                packageSymbol: packageSymbol, symbols: symbols, interner: interner, types: types
            )
        }
    }

    private func registerSyntheticCoercionFunction(
        named name: String,
        externalLinkName: String,
        receiverType: TypeID,
        parameters: [(name: String, type: TypeID)],
        returnType: TypeID,
        packageFQName: [InternedString],
        packageSymbol: SymbolID,
        symbols: SymbolTable,
        interner: StringInterner,
        types: TypeSystem
    ) {
        let functionName = interner.intern(name)
        let functionFQName = packageFQName + [functionName]

        // KUU-2673: the existence check reads every candidate's signature.
        // When some of them are still lazy imported shells, re-run this whole
        // registration once the first such candidate materializes instead of
        // decoding it eagerly.
        if symbols.deferWorkUntilImportedMemberMaterializes(at: functionFQName, work: { [self] in
            registerSyntheticCoercionFunction(
                named: name,
                externalLinkName: externalLinkName,
                receiverType: receiverType,
                parameters: parameters,
                returnType: returnType,
                packageFQName: packageFQName,
                packageSymbol: packageSymbol,
                symbols: symbols,
                interner: interner,
                types: types
            )
        }) {
            return
        }

        if symbols.lookupAll(fqName: functionFQName).contains(where: { symbolID in
            guard let signature = symbols.functionSignature(for: symbolID) else { return false }
            return signature.receiverType == receiverType
                && signature.parameterTypes == parameters.map(\.type)
                && signature.returnType == returnType
        }) {
            return
        }
        let functionSymbol = symbols.define(
            kind: .function,
            name: functionName,
            fqName: functionFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(packageSymbol, for: functionSymbol)
        symbols.setExternalLinkName(externalLinkName, for: functionSymbol)

        var valueParameterSymbols: [SymbolID] = []
        for param in parameters {
            let paramName = interner.intern(param.name)
            let paramSymbol = symbols.define(
                kind: .valueParameter,
                name: paramName,
                fqName: functionFQName + [paramName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(functionSymbol, for: paramSymbol)
            valueParameterSymbols.append(paramSymbol)
        }

        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiverType,
                parameterTypes: parameters.map(\.type),
                returnType: returnType,
                isSuspend: false,
                valueParameterSymbols: valueParameterSymbols,
                valueParameterHasDefaultValues: Array(repeating: false, count: parameters.count),
                valueParameterIsVararg: Array(repeating: false, count: parameters.count)
            ),
            for: functionSymbol
        )
    }
}

struct SyntheticCoercionRows {
    let register: (
        _ name: String, _ externalLinkName: String, _ receiverType: TypeID,
        _ parameters: [(name: String, type: TypeID)], _ returnType: TypeID
    ) -> Void

    func fn(
        _ name: String, _ externalLinkName: String, on receiverType: TypeID,
        _ parameters: [(name: String, type: TypeID)] = [], ret returnType: TypeID
    ) {
        register(name, externalLinkName, receiverType, parameters, returnType)
    }
}
