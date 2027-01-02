
extension DataFlowSemaPhase {
    func registerSyntheticCoercionStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        nativeSourceIndex: BundledDeclarationIndex,
        jvmSourceIndex: BundledDeclarationIndex
    ) {
        let kotlinPkg: [InternedString] = [interner.intern("kotlin")]

        if symbols.lookup(fqName: kotlinPkg) != nil {
            // Native sources already own these actual Kotlin conversions.
            // Source-absent targets and bare mode use the compiler primitive
            // member, never a second package-level extension adapter.
            let signedConversionMembers: [(String, TypeID, String, TypeID, String)] = [
                ("Int", types.intType, "toByte", types.byteType, "kk_int_to_byte"),
                ("Int", types.intType, "toShort", types.shortType, "kk_int_to_short"),
                ("Long", types.longType, "toByte", types.byteType, "kk_long_to_byte"),
                ("Long", types.longType, "toShort", types.shortType, "kk_long_to_short"),
                ("Int", types.intType, "toLong", types.longType, "kk_int_to_long"),
                ("Int", types.intType, "toFloat", types.floatType, "kk_int_to_float"),
                ("Long", types.longType, "toInt", types.intType, "kk_long_to_int"),
                ("Long", types.longType, "toFloat", types.floatType, "kk_long_to_float"),
                ("Long", types.longType, "toDouble", types.doubleType, "kk_long_to_double"),
            ]
            for (ownerName, receiver, name, result, link) in signedConversionMembers {
                let owner = kotlinPkg + [interner.intern(ownerName)]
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

            for stub in signedConversionDeclarations(types) {
                let ownerName = stub.ownerName
                let owner = kotlinPkg + [interner.intern(ownerName)]
                guard !nativeSourceIndex.contains(owner: owner, name: interner.intern(stub.name), arity: 0) else {
                    continue
                }
                if stub.isExtension {
                    guard !jvmSourceIndex.containsSourceTopLevelFunctionExtension(
                        ownerFQName: owner, name: interner.intern(stub.name), arity: 0
                    ) else { continue }
                    registerSyntheticPackageExtensionFunctionIfAbsent(
                        named: stub.name, packageFQName: kotlinPkg, receiverType: stub.receiver,
                        externalLinkName: stub.link, returnType: stub.result,
                        symbols: symbols, interner: interner
                    )
                    continue
                }
                registerSyntheticFunctionStub(
                    named: stub.name, ownerFQName: owner,
                    parentSymbol: ensureClassSymbol(named: ownerName, in: kotlinPkg, symbols: symbols, interner: interner),
                    receiverType: stub.receiver, parameters: [], returnType: stub.result,
                    externalLinkName: stub.link, flags: [.synthetic, .compilerDefinedMember],
                    matchReturnType: true, types: types, symbols: symbols, interner: interner
                )
            }
        }
    }

    private func signedConversionDeclarations(_ types: TypeSystem) -> [(
        ownerName: String, name: String, link: String, receiver: TypeID, result: TypeID, isExtension: Bool
    )] {
        let signedIntegerConversions: [(
            ownerName: String, name: String, link: String, receiver: TypeID, result: TypeID
        )] = [
            ("Int", "toUByte", "kk_int_to_ubyte", types.intType, types.ubyteType),
            ("Int", "toUShort", "kk_int_to_ushort", types.intType, types.ushortType),
            ("Int", "toUInt", "kk_int_to_uint", types.intType, types.uintType),
            ("Int", "toULong", "kk_int_to_ulong", types.intType, types.ulongType),
            ("Long", "toUByte", "kk_long_to_ubyte", types.longType, types.ubyteType),
            ("Long", "toUShort", "kk_long_to_ushort", types.longType, types.ushortType),
            ("Long", "toUInt", "kk_long_to_uint", types.longType, types.uintType),
            ("Long", "toULong", "kk_long_to_ulong", types.longType, types.ulongType),
            ("Byte", "toUInt", "kk_int_to_uint", types.byteType, types.uintType),
            ("Byte", "toULong", "kk_int_to_ulong", types.byteType, types.ulongType),
            ("Byte", "toFloat", "kk_int_to_float", types.byteType, types.floatType),
            ("Byte", "toDouble", "kk_int_to_double_bits", types.byteType, types.doubleType),
            ("Byte", "toUByte", "kk_int_to_ubyte", types.byteType, types.ubyteType),
            ("Byte", "toUShort", "kk_int_to_ushort", types.byteType, types.ushortType),
            ("Short", "toByte", "kk_int_to_byte", types.shortType, types.byteType),
            ("Short", "toUInt", "kk_int_to_uint", types.shortType, types.uintType),
            ("Short", "toULong", "kk_int_to_ulong", types.shortType, types.ulongType),
            ("Short", "toFloat", "kk_int_to_float", types.shortType, types.floatType),
            ("Short", "toDouble", "kk_int_to_double_bits", types.shortType, types.doubleType),
            ("Short", "toUByte", "kk_int_to_ubyte", types.shortType, types.ubyteType),
            ("Short", "toUShort", "kk_int_to_ushort", types.shortType, types.ushortType),
        ]
        return signedIntegerConversions.map { stub in
            (stub.ownerName, stub.name, stub.link, stub.receiver, stub.result, types.isUnsigned(stub.result))
        }
    }

    func obsoletePrecomputedConversion(
        in metadata: IndexedMetadataFile, symbols: SymbolTable, types: TypeSystem
    ) -> String? {
        for stub in signedConversionDeclarations(types) where stub.isExtension {
            let owner = "kotlin.\(stub.ownerName)"
            let member = "\(owner).\(stub.name)"
            for position in metadata.fQNameRange(matching: member) {
                let entry = metadata.entries[metadata.entryIndex(sortedByFQNameAt: position)]
                let header = entry.compactRecord
                guard header.kind == .function, header.arity == 0,
                      header.receiverOwnerFQName == owner, header.externalLinkName == stub.link,
                      let record = metadata.record(for: entry),
                      record.callableBodyOrigin == .noSourceBody, record.annotations.isEmpty else { continue }
                let type = types.make(.functionType(FunctionType(
                    receiver: stub.receiver, params: [], returnType: stub.result
                )))
                if record.typeSignature == NameMangler().encodeType(
                    type, symbols: symbols, types: types, nameResolver: nil,
                    unboxValueClasses: false, preservePlatformNullability: true
                ) {
                    return member
                }
            }
        }
        return nil
    }
}
