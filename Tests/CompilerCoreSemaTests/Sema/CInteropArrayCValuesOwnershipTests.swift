@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CInteropArrayCValuesOwnershipTests {
    @Test
    func syntheticCInteropShapeRegistrationPreservesFirstTypeAllocationOrder() throws {
        let phase = DataFlowSemaPhase()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlinx", "cinterop"], symbols: symbols, interner: interner)
        func nominal(_ name: String) -> SymbolID {
            phase.ensureClassSymbol(named: name, in: pkg, symbols: symbols, interner: interner)
        }
        let cValuesRef = nominal("CValuesRef")
        let cValue = nominal("CValue")
        let cValues = nominal("CValues")
        let cPointer = nominal("CPointer")
        let cPointed = nominal("CPointed")
        let cVariable = nominal("CVariable")
        let pointedType = types.make(.classType(ClassType(classSymbol: cPointed, nullability: .nonNull)))
        let variableType = types.make(.classType(ClassType(classSymbol: cVariable, nullability: .nonNull)))
        let initialCount = types.internedTypeCount
        phase.registerCInteropCValuesShapes(
            cinteropPkg: pkg, cValuesRefSymbol: cValuesRef, cValueSymbol: cValue,
            cValuesSymbol: cValues, cPointerSymbol: cPointer, cPointedType: pointedType,
            cVariableType: variableType, symbols: symbols, types: types, interner: interner
        )
        let refBinder = try #require(types.nominalTypeParameterSymbols(for: cValuesRef).first)
        let valueBinder = try #require(types.nominalTypeParameterSymbols(for: cValue).first)
        let expectedRefBinder = TypeID(rawValue: Int32(initialCount))
        let expectedValueBinder = TypeID(rawValue: Int32(initialCount + 3))
        let expectedRefOwner = TypeID(rawValue: Int32(initialCount + 1))
        let expectedPointer = TypeID(rawValue: Int32(initialCount + 2))
        let expectedValueOwner = TypeID(rawValue: Int32(initialCount + 4))
        #expect(types.internedTypeCount == initialCount + 5)
        #expect(types.kind(of: expectedRefBinder) == .typeParam(TypeParamType(symbol: refBinder, nullability: .nonNull)))
        #expect(types.kind(of: expectedRefOwner) == .classType(ClassType(
            classSymbol: cValuesRef, args: [.invariant(expectedRefBinder)], nullability: .nonNull
        )))
        #expect(types.kind(of: expectedPointer) == .classType(ClassType(
            classSymbol: cPointer, args: [.invariant(expectedRefBinder)], nullability: .nonNull
        )))
        #expect(types.kind(of: expectedValueBinder) == .typeParam(TypeParamType(symbol: valueBinder, nullability: .nonNull)))
        #expect(types.kind(of: expectedValueOwner) == .classType(ClassType(
            classSymbol: cValue, args: [.invariant(expectedValueBinder)], nullability: .nonNull
        )))
        #expect(symbols.propertyType(for: cValuesRef) == expectedRefOwner)
        #expect(symbols.propertyType(for: cValue) == expectedValueOwner)
        #expect(symbols.typeParameterUpperBounds(for: refBinder) == [pointedType])
        #expect(symbols.typeParameterUpperBounds(for: valueBinder) == [variableType])

        let pointerVar = nominal("CPointerVarOf")
        let function = nominal("CFunction")
        let boolVar = nominal("BooleanVarOf")
        let byteVar = nominal("ByteVarOf")
        let variableTypeClass = nominal("Type")
        let primitiveVar = nominal("CPrimitiveVar")
        let nativePtr = nominal("NativePtr")
        let nativePtrType = types.make(.classType(ClassType(classSymbol: nativePtr, nullability: .nonNull)))
        let varInitialCount = types.internedTypeCount
        phase.registerCInteropVarOfShapes(
            cinteropPkg: pkg, cPointerVarOfSymbol: pointerVar, cFunctionSymbol: function,
            booleanVarOfSymbol: boolVar, byteVarOfSymbol: byteVar, cVariableSymbol: cVariable,
            cVariableTypeSymbol: variableTypeClass, cPrimitiveVarSymbol: primitiveVar,
            cPointedSymbol: cPointed, cPointerSymbol: cPointer, nativePtrType: nativePtrType,
            symbols: symbols, types: types, interner: interner
        )
        let varBinder = try #require(types.nominalTypeParameterSymbols(for: pointerVar).first)
        let expectedVarBinder = TypeID(rawValue: Int32(varInitialCount))
        let expectedVarOwner = TypeID(rawValue: Int32(varInitialCount + 1))
        let expectedStarPointer = TypeID(rawValue: Int32(varInitialCount + 2))
        #expect(types.kind(of: expectedVarBinder) == .typeParam(TypeParamType(symbol: varBinder, nullability: .nonNull)))
        #expect(types.kind(of: expectedVarOwner) == .classType(ClassType(
            classSymbol: pointerVar, args: [.invariant(expectedVarBinder)], nullability: .nonNull
        )))
        #expect(types.kind(of: expectedStarPointer) == .classType(ClassType(
            classSymbol: cPointer, args: [.star], nullability: .nonNull
        )))
        #expect(symbols.propertyType(for: pointerVar) == expectedVarOwner)
        #expect(symbols.parentSymbol(for: varBinder) == pointerVar)
        #expect(symbols.typeParameterUpperBounds(for: varBinder) == [expectedStarPointer])
    }

    @Test
    func syntheticCInteropBinderSetupPreservesAliasesAndNominalProjections() throws {
        for existing in [false, true] {
            let phase = DataFlowSemaPhase()
            let symbols = SymbolTable()
            let types = TypeSystem()
            let interner = StringInterner()
            types.symbolTable = symbols
            let packagePath = phase.ensurePackage(path: ["kotlinx", "cinterop"], symbols: symbols, interner: interner)
            let packageID = try #require(symbols.lookup(fqName: packagePath))
            let base = phase.ensureClassSymbol(named: "Base", in: packagePath, symbols: symbols, interner: interner)
            let owner = phase.ensureClassSymbol(named: "Owner", in: packagePath, symbols: symbols, interner: interner)
            let aliasPath = packagePath + [interner.intern("Alias")]
            let ownerPath = packagePath + [interner.intern("Owner")]
            let parameterName = interner.intern("T")
            var existingBinders: [SymbolID] = []
            if existing {
                _ = try #require(phase.ensureSyntheticCInteropTypeAliasSymbol(
                    named: "Alias", in: packagePath, packageSymbol: packageID,
                    symbols: symbols, interner: interner
                ))
                for path in [aliasPath, ownerPath] {
                    let id = symbols.define(
                        kind: .typeParameter, name: parameterName, fqName: path + [parameterName],
                        declSite: nil, visibility: .private, flags: [.synthetic]
                    )
                    existingBinders.append(id)
                }
            }
            var previousIDs: [SymbolID] = []
            for _ in 0 ..< 2 {
                phase.registerSyntheticCInteropSingleTypeParameterTypeAlias(
                    named: "Alias", in: packagePath, packageSymbol: packageID,
                    parameterName: "T", targetSymbol: base,
                    symbols: symbols, types: types, interner: interner
                )
                phase.configureSingleTypeParameterNominal(
                    ownerSymbol: owner, fqName: ownerPath, parameterName: "T",
                    supertype: base, supertypeIsGeneric: !existing,
                    symbols: symbols, types: types, interner: interner
                )
                let alias = try #require(symbols.lookup(fqName: aliasPath))
                #expect(symbols.symbol(alias)?.kind == .typeAlias)
                #expect(symbols.parentSymbol(for: alias) == packageID)
                var ids: [SymbolID] = []
                for path in [aliasPath, ownerPath] {
                    let binders = symbols.lookupAll(fqName: path + [parameterName])
                    try #require(binders.count == 1)
                    let binder = try #require(binders.first)
                    let info = try #require(symbols.symbol(binder))
                    #expect(info.kind == .typeParameter)
                    #expect(info.visibility == .private)
                    #expect(info.flags == (existing ? [.synthetic] : []))
                    ids.append(binder)
                }
                #expect(ids[0] != ids[1])
                #expect(symbols.typeAliasTypeParameters(for: alias) == [ids[0]])
                #expect(types.nominalTypeParameterSymbols(for: owner) == [ids[1]])
                #expect(types.nominalTypeParameterVariances(for: owner) == [.invariant])
                let aliasParamType = types.make(.typeParam(TypeParamType(symbol: ids[0], nullability: .nonNull)))
                let ownerParamType = types.make(.typeParam(TypeParamType(symbol: ids[1], nullability: .nonNull)))
                #expect(symbols.typeAliasUnderlyingType(for: alias) == types.make(.classType(ClassType(
                    classSymbol: base, args: [.invariant(aliasParamType)], nullability: .nonNull
                ))))
                #expect(symbols.propertyType(for: owner) == types.make(.classType(ClassType(
                    classSymbol: owner, args: [.invariant(ownerParamType)], nullability: .nonNull
                ))))
                let expectedArgs: [TypeArg] = existing ? [] : [.invariant(ownerParamType)]
                #expect(symbols.directSupertypes(for: owner) == [base])
                #expect(types.directNominalSupertypes(for: owner) == [base])
                #expect(symbols.supertypeTypeArgs(for: owner, supertype: base) == expectedArgs)
                #expect(types.nominalSupertypeTypeArgs(for: owner, supertype: base) == expectedArgs)
                if existing {
                    #expect(ids == existingBinders)
                }
                if !previousIDs.isEmpty {
                    #expect(ids == previousIDs)
                }
                previousIDs = ids
            }
            #expect(phase.syntheticClassType(
                packagePath: ["kotlinx", "cinterop"], name: "Owner",
                symbols: symbols, types: types, interner: interner
            ) == types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull))))
            #expect(phase.syntheticClassType(
                packagePath: ["kotlinx", "cinterop"], name: "Missing",
                symbols: symbols, types: types, interner: interner
            ) == types.anyType)
        }
    }

    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func arraysRetainDistinctConcreteLinkedOverloads(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class, kotlin.ExperimentalUnsignedTypes::class)
            import kotlinx.cinterop.*
            fun uints(values: UIntArray): CValues<UIntVar> = values.toCValues()
            fun ulongs(values: ULongArray): CValues<ULongVar> = values.toCValues()
            fun ubytes(values: UByteArray): CValues<UByteVar> = values.toCValues()
            fun bytes(values: ByteArray): CValues<ByteVar> = values.toCValues()
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let calls = memberCallExprIDs(named: "toCValues", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 4)
        let rows = [
            ("UIntArray", "UIntVar", "kk_uIntArray_toCValues"),
            ("ULongArray", "ULongVar", "kk_uLongArray_toCValues"),
            ("UByteArray", "UByteVar", "kk_uByteArray_toCValues"),
        ]
        let cValuesSymbol = try #require(ctx.symbol("kotlinx.cinterop.CValues"))
        for (array, element, link) in rows {
            let arraySymbol = try #require(symbols.lookupNominal(fqName: ["kotlin", array].map(ctx.interner.intern)))
            let elementSymbol = try #require(ctx.symbol("kotlinx.cinterop.\(element)"))
            let receiverType = sema.types.make(.classType(ClassType(
                classSymbol: arraySymbol, args: [], nullability: .nonNull
            )))
            let elementType = sema.types.make(.classType(ClassType(
                classSymbol: elementSymbol, args: [], nullability: .nonNull
            )))
            let expectedResult = sema.types.make(.classType(ClassType(
                classSymbol: cValuesSymbol, args: [.invariant(elementType)], nullability: .nonNull
            )))
            let exactCalls = calls.filter { id in
                guard case let .memberCall(receiver, _, _, _, _)? = ast.arena.expr(id) else { return false }
                return sema.bindings.exprType(for: receiver) == receiverType
            }
            #expect(exactCalls.count == 1)
            let call = try #require(exactCalls.first)
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(symbols.functionSignature(for: callee))
            #expect(mode.matchesOrigin(of: callee, in: ctx))
            #expect(symbols.externalLinkName(for: callee) == link)
            #expect(signature.receiverType == receiverType)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == expectedResult)
            #expect(!signature.canThrow)
        }
        // The signed ByteArray result uses the ByteVarOf<Byte>
        // nominal shape underneath the Kotlin ByteVar alias.
        let byteArray = try #require(symbols.lookupNominal(fqName: ["kotlin", "ByteArray"].map(ctx.interner.intern)))
        let byteVar = try #require(ctx.symbol("kotlinx.cinterop.ByteVarOf"))
        let byteReceiver = sema.types.make(.classType(ClassType(
            classSymbol: byteArray, args: [], nullability: .nonNull
        )))
        let byteElement = sema.types.make(.classType(ClassType(
            classSymbol: byteVar, args: [.invariant(sema.types.byteType)], nullability: .nonNull
        )))
        let byteResult = sema.types.make(.classType(ClassType(
            classSymbol: cValuesSymbol, args: [.invariant(byteElement)], nullability: .nonNull
        )))
        let byteCallees = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
            .filter { symbols.externalLinkName(for: $0) == "kk_byteArray_toCValues" }
        #expect(byteCallees.count == 1)
        let byteCallee = try #require(byteCallees.first)
        let byteSignature = try #require(symbols.functionSignature(for: byteCallee))
        #expect(mode.matchesOrigin(of: byteCallee, in: ctx))
        #expect(byteSignature.receiverType == byteReceiver)
        #expect(byteSignature.parameterTypes.isEmpty)
        #expect(byteSignature.returnType == byteResult)
        #expect(!byteSignature.canThrow)
    }

    @Test(arguments: [false, true])
    func unrelatedReceiverAndWrongElementTypeAreRejected(includeStdlib: Bool) throws {
        let invalid = [
            "fun bad(values: String) = values.toCValues()",
            "fun bad(values: UIntArray): CValues<ULongVar> = values.toCValues()",
            "fun bad(values: ByteArray): CValues<UByteVar> = values.toCValues()",
        ]
        for source in invalid {
            let path = "/virtual/invalid-cvalues.kt"
            let ctx = makeCompilationContext(
                inputs: [path], includeStdlib: includeStdlib,
                allowDefaultStdlibLibrary: false
            )
            _ = ctx.sourceManager.addFile(path: path, contents: Data("""
                @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class, kotlin.ExperimentalUnsignedTypes::class)
                import kotlinx.cinterop.*
                \(source)
                """.utf8))
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError, "Expected rejection: \(source)")
        }
    }
}
