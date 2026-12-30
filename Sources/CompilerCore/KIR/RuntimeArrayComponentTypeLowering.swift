func runtimeArrayComponentTypeExpr<Instructions: RangeReplaceableCollection>(
    for type: TypeID,
    useReifiedToken: Bool = true,
    declaredCallableSignature: FunctionSignature? = nil,
    context: KIRLoweringContext? = nil,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout Instructions
) -> KIRExprID where Instructions.Element == KIRInstruction {
    func integer(_ value: Int64) -> KIRExprID {
        let result = arena.appendExpr(.intLiteral(value), type: sema.types.intType)
        instructions.append(.constValue(result: result, value: .intLiteral(value)))
        return result
    }

    let plan = LeanParser.runtimeArrayComponentPlan(
        for: type, useReifiedToken: useReifiedToken,
        declaredCallableSignature: declaredCallableSignature, sema: sema, interner: interner
    )
    var component: KIRExprID
    if let parameter = plan.reifiedParameter {
        let symbol = SyntheticSymbolScheme.reifiedKTypeSymbol(for: parameter)
        let capturedKType: KIRExprID
        if let captured = context?.localValue(for: symbol) {
            capturedKType = captured
        } else {
            capturedKType = arena.appendExpr(.symbolRef(symbol), type: sema.types.intType)
            instructions.append(.constValue(result: capturedKType, value: .symbolRef(symbol)))
        }
        component = arena.appendTemporary(type: sema.types.intType)
        instructions.append(.call(
            callee: interner.intern("__kk_ktype_component_descriptor"),
            arguments: [capturedKType], result: component, canThrow: false
        ))
    } else {
        component = integer(0)
    }

    for classifier in plan.classifiers {
        if case let .classType(nominal) = sema.types.kind(of: classifier) {
            appendTypeAncestryRegistrations(
                rootSymbol: nominal.classSymbol, sema: sema, arena: arena,
                interner: interner, instructions: &instructions
            )
        }
        let token = integer(RuntimeTypeCheckToken.encode(type: classifier, sema: sema, interner: interner))
        let descriptor = arena.appendTemporary(type: sema.types.intType)
        instructions.append(.call(
            callee: interner.intern("__kk_array_component_type"),
            arguments: [token, component], result: descriptor, canThrow: false
        ))
        component = descriptor
    }
    return component
}

func referenceArrayComponentProjection(_ type: TypeID?, sema: SemaModule, interner: StringInterner) -> TypeArg? {
    guard let type, case let .classType(nominal) = sema.types.kind(of: type),
          sema.symbols.symbol(nominal.classSymbol)?.fqName == [interner.intern("kotlin"), interner.intern("Array")]
    else { return nil }
    return nominal.args.first
}

func referenceArrayElementType(_ type: TypeID?, sema: SemaModule, interner: StringInterner) -> TypeID? {
    guard let projection = referenceArrayComponentProjection(type, sema: sema, interner: interner) else { return nil }
    return LeanParser.runtimeArrayProjectedElement(projection, anyType: sema.types.anyType)
}

@discardableResult
func appendRuntimeArrayComponentTag<Instructions: RangeReplaceableCollection>(
    _ array: KIRExprID,
    arrayType: TypeID?,
    context: KIRLoweringContext? = nil,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout Instructions
) -> KIRExprID where Instructions.Element == KIRInstruction {
    guard let typeID = runtimeArrayNominalTypeID(arrayType, sema: sema, interner: interner) else { return array }
    // KUU-3537: arrays are never constructed via kk_object_new, so their
    // declared supertypes (e.g. `IntArray : Cloneable`) would otherwise never
    // reach the runtime type graph — emit the ancestry edges at the same
    // point the nominal tag is applied, for both the native `typeParents`
    // table and the WASM `is_assignable` edge walk.
    if let arrayType, case let .classType(arrayClass) = sema.types.kind(of: arrayType) {
        appendTypeAncestryRegistrations(
            rootSymbol: arrayClass.classSymbol, sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        )
    }
    let typeIDExpr = arena.appendExpr(.intLiteral(typeID), type: sema.types.intType)
    instructions.append(.constValue(result: typeIDExpr, value: .intLiteral(typeID)))
    let nominallyTagged = arena.appendTemporary(type: arrayType)
    instructions.append(.call(callee: interner.intern("kk_array_tag_type"), arguments: [array, typeIDExpr], result: nominallyTagged, canThrow: false))
    guard let element = referenceArrayElementType(arrayType, sema: sema, interner: interner) else { return nominallyTagged }
    let component = runtimeArrayComponentTypeExpr(
        for: element, context: context, sema: sema, arena: arena, interner: interner, instructions: &instructions
    )
    let result = arena.appendTemporary(type: arrayType)
    instructions.append(.call(
        callee: interner.intern("__kk_array_tag_component"),
        arguments: [nominallyTagged, component], result: result, canThrow: false
    ))
    return result
}
