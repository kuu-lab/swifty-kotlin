extension CallLowerer {
    func tryEmitEnumHashCodeCall(
        chosenCallee: SymbolID?,
        receiver: MemberCallReceiver,
        arguments: [KIRExprID],
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Bool {
        guard let chosenCallee,
              let receiverType = receiver.type(in: sema),
              let receiverClass = resolveClassTypeSymbol(receiverType, sema: sema)
        else {
            return false
        }

        let isEnum = receiverClass.symbol.kind == .enumClass
        let classID = isEnum ? RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: receiverClass.classType.classSymbol, sema: sema, interner: interner
        ) : 0
        let fqName = sema.symbols.symbol(chosenCallee)?.fqName
        let linkName = sema.symbols.externalLinkName(for: chosenCallee)
        let firstArgument = arguments.first
        let input = EnumHashCodeInput(
            enumHashCodeName: fqName == ["kotlin", "Enum", "hashCode"].map(interner.intern) ? 1 : 0,
            anyHashCodeLink: linkName == "kk_any_member_hashCode" ? 1 : 0,
            hasFirstArgument: firstArgument == nil ? 0 : 1,
            receiver: UInt32(bitPattern: receiver.loweredID.rawValue),
            firstArgument: UInt32(bitPattern: firstArgument?.rawValue ?? 0),
            enumClass: isEnum ? 1 : 0,
            nonNullClass: receiverClass.classType.nullability == .nonNull ? 1 : 0,
            classID: UInt64(bitPattern: classID)
        )
        guard LeanParser.shouldEmitEnumHashCode(input) else { return false }

        let intType = sema.types.make(.primitive(.int, .nonNull))
        let ordinal = arena.appendTemporary(type: intType)
        instructions.append(.call(callee: interner.intern("kk_unbox_int"), arguments: [receiver.loweredID], result: ordinal, canThrow: false))

        let classIDExpr = arena.appendExpr(.intLiteral(classID), type: intType)
        instructions.append(.constValue(result: classIDExpr, value: .intLiteral(classID)))
        instructions.append(.call(callee: interner.intern("kk_enum_hash_code"), arguments: [ordinal, classIDExpr], result: result, canThrow: false))
        return true
    }
}
