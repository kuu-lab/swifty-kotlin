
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

            let doubleOwner = kotlinPkg + [interner.intern("Double")]
            if !nativeSourceIndex.contains(owner: doubleOwner, name: interner.intern("toFloat"), arity: 0) {
                // The bare compiler owns the genuine primitive member. The
                // ordinary stub registrar also honours imported stdlib owners.
                registerSyntheticFunctionStub(
                    named: "toFloat", ownerFQName: doubleOwner,
                    parentSymbol: ensureClassSymbol(named: "Double", in: kotlinPkg, symbols: symbols, interner: interner),
                    receiverType: types.doubleType, parameters: [],
                    returnType: types.floatType, externalLinkName: "kk_double_to_float",
                    flags: [.synthetic, .compilerDefinedMember], matchReturnType: true,
                    types: types, symbols: symbols, interner: interner
                )
            }

            // Unsigned integer conversion functions (KUU-919). For
            // conversions without bundled declarations, an
            // implicit-receiver call such as `toShort()` inside
            // `fun UShort.f()` had no receiver-matching `kotlin.toX` overload
            // and failed overload resolution. Explicit receivers are already
            // handled by the primitive-member fast path; these stubs expose
            // the same surface to implicit-receiver calls. Same-type identity
            // conversions (UByte.toUByte() etc.) have no runtime callee and
            // are intentionally omitted.
            let unsignedConversionStubs: [(
                name: String,
                link: String,
                receiver: TypeID,
                result: TypeID
            )] = [
                ("toByte", "kk_ubyte_to_byte", types.ubyteType, types.byteType),
                ("toShort", "kk_ubyte_to_short", types.ubyteType, types.shortType),
                ("toInt", "kk_ubyte_to_int", types.ubyteType, types.intType),
                ("toLong", "kk_ubyte_to_long", types.ubyteType, types.longType),
                ("toFloat", "kk_ubyte_to_float", types.ubyteType, types.floatType),
                ("toDouble", "kk_ubyte_to_double", types.ubyteType, types.doubleType),
                ("toUInt", "kk_ubyte_to_uint", types.ubyteType, types.uintType),
                ("toULong", "kk_ubyte_to_ulong", types.ubyteType, types.ulongType),
                ("toUShort", "kk_ubyte_to_ushort", types.ubyteType, types.ushortType),
                ("toByte", "kk_ushort_to_byte", types.ushortType, types.byteType),
                ("toShort", "kk_ushort_to_short", types.ushortType, types.shortType),
                ("toInt", "kk_ushort_to_int", types.ushortType, types.intType),
                ("toLong", "kk_ushort_to_long", types.ushortType, types.longType),
                ("toFloat", "kk_ushort_to_float", types.ushortType, types.floatType),
                ("toDouble", "kk_ushort_to_double", types.ushortType, types.doubleType),
                ("toUByte", "kk_ushort_to_ubyte", types.ushortType, types.ubyteType),
                ("toUInt", "kk_ushort_to_uint", types.ushortType, types.uintType),
                ("toULong", "kk_ushort_to_ulong", types.ushortType, types.ulongType),
                ("toByte", "kk_uint_to_byte", types.uintType, types.byteType),
                ("toShort", "kk_uint_to_short", types.uintType, types.shortType),
                ("toInt", "kk_uint_to_int", types.uintType, types.intType),
                ("toLong", "kk_uint_to_long", types.uintType, types.longType),
                ("toFloat", "kk_uint_to_float", types.uintType, types.floatType),
                ("toDouble", "kk_uint_to_double", types.uintType, types.doubleType),
                ("toUByte", "kk_uint_to_ubyte", types.uintType, types.ubyteType),
                ("toUShort", "kk_uint_to_ushort", types.uintType, types.ushortType),
                ("toULong", "kk_uint_to_ulong", types.uintType, types.ulongType),
                ("toByte", "kk_ulong_to_byte", types.ulongType, types.byteType),
                ("toShort", "kk_ulong_to_short", types.ulongType, types.shortType),
                ("toInt", "kk_ulong_to_int", types.ulongType, types.intType),
                ("toLong", "kk_ulong_to_long", types.ulongType, types.longType),
                ("toFloat", "kk_ulong_to_float", types.ulongType, types.floatType),
                ("toDouble", "kk_ulong_to_double", types.ulongType, types.doubleType),
                ("toUByte", "kk_ulong_to_ubyte", types.ulongType, types.ubyteType),
                ("toUShort", "kk_ulong_to_ushort", types.ulongType, types.ushortType),
            ]
            let ulongOwner = kotlinPkg + [interner.intern("ULong")]
            let ubyteOwner = kotlinPkg + [interner.intern("UByte")]
            let ushortOwner = kotlinPkg + [interner.intern("UShort")]
            let uintOwner = kotlinPkg + [interner.intern("UInt")]
            for stub in unsignedConversionStubs {
                if stub.receiver == types.ulongType,
                   nativeSourceIndex.contains(owner: ulongOwner, name: interner.intern(stub.name), arity: 0)
                {
                    continue
                }
                if stub.receiver == types.ubyteType,
                   nativeSourceIndex.contains(owner: ubyteOwner, name: interner.intern(stub.name), arity: 0)
                {
                    continue
                }
                if stub.receiver == types.ushortType,
                   nativeSourceIndex.contains(owner: ushortOwner, name: interner.intern(stub.name), arity: 0)
                {
                    continue
                }
                if stub.receiver == types.uintType,
                   nativeSourceIndex.contains(owner: uintOwner, name: interner.intern(stub.name), arity: 0)
                {
                    continue
                }
                coercions.fn(stub.name, stub.link, on: stub.receiver, ret: stub.result)
            }

            // Source-backed on the Native stdlib lane; retain the same
            // built-in conversion when that declaration isn't available.
            // Use the source index: old artifacts may index synthetic records.
            // The existing exact signature check handles imported overloads.
            if !nativeSourceIndex.contains(owner: ulongOwner, name: interner.intern("toUInt"), arity: 0) {
                // KSP-1533: truncate the shared raw 64-bit representation.
                coercions.fn("toUInt", "kk_long_to_uint", on: types.ulongType, ret: types.uintType)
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
