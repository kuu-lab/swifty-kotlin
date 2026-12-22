import Foundation

extension JVMFunctionBuilder {
    static let numericConversions: [String: JVMValueType] = [
        "toByte": .byte, "toShort": .short, "toChar": .char, "toInt": .int,
        "toLong": .long, "toFloat": .float, "toDouble": .double,
        "toUByte": .ubyte, "toUShort": .ushort, "toUInt": .uint, "toULong": .ulong,
    ]

    private static let scalarBinaryOperations: [String: BinaryOp] = [
        "plus": .add, "minus": .subtract, "times": .multiply, "div": .divide, "rem": .modulo,
        "and": .bitwiseAnd, "or": .bitwiseOr, "xor": .bitwiseXor, "shl": .shl, "shr": .shr, "ushr": .ushr,
    ]

    func implicitSelectedScalarCall(
        _ symbolID: SymbolID, args: [CallArgument], id: ExprID
    ) throws -> JVMIntrinsicResult? {
        let sema = program.sema
        guard let symbol = sema.symbols.symbol(symbolID),
              let signature = sema.symbols.functionSignature(for: symbolID),
              let receiverType = signature.receiverType,
              case let .primitive(primitive, nullability) = sema.types.kind(of: receiverType),
              let receiver = implicitExtensionReceiver(id)
        else { return nil }
        let isNominalPrimitiveMember = symbol.flags.contains(.compilerDefinedMember)
        let isSignedPackageAdapter = symbol.flags.contains(.synthetic) && symbol.declSite == nil
            && symbol.fqName == [context.interner.intern("kotlin"), symbol.name]
            && nullability == .nonNull && [.byte, .short, .int, .long].contains(primitive)
        if args.isEmpty, signature.parameterTypes.isEmpty,
           let target = Self.numericConversions[context.interner.resolve(symbol.name)],
           isNominalPrimitiveMember || (isSignedPackageAdapter && (target == .float || target == .double)),
           target == (try program.type(signature.returnType))
        {
            // Bare compilation can select a compiler-owned package adapter
            // for signed-to-floating conversions instead of a nominal member.
            return JVMIntrinsicResult(value: try convert(receiver, to: target))
        }
        guard isNominalPrimitiveMember else { return nil }
        if isCompilerDefinedBooleanNot(symbolID, args: args) {
            return try emitBooleanNot(receiver)
        }
        if args.isEmpty, signature.parameterTypes.isEmpty,
           sema.symbols.externalLinkName(for: symbolID) == "kk_op_inv" {
            return try emitIntegralInverse(receiver, type: program.type(signature.returnType))
        }
        guard let op = Self.scalarBinaryOperations[context.interner.resolve(symbol.name)],
              signature.parameterTypes.count == 1, args.count == 1, !args[0].isSpread
        else { return nil }
        return try emitScalarBinaryMember(op, receiver: receiver, argument: args[0].expr, resultType: program.expressionType(id))
    }

    private func isCompilerDefinedBooleanNot(_ symbol: SymbolID, args: [CallArgument]) -> Bool {
        let sema = program.sema
        return args.isEmpty
            && sema.symbols.symbol(symbol)?.flags.contains(.compilerDefinedMember) == true
            && sema.symbols.externalLinkName(for: symbol) == "kk_op_not"
    }

    private func emitBooleanNot(_ receiver: JVMValue) throws -> JVMIntrinsicResult {
        let operand = try convert(receiver, to: .boolean)
        let result = try value(.boolean)
        instructions.append(.unary(.not, operand, result))
        return JVMIntrinsicResult(value: result)
    }

    private func emitIntegralInverse(_ receiver: JVMValue, type: JVMValueType) throws -> JVMIntrinsicResult {
        let source = try convert(receiver, to: type), result = try value(type)
        let bits = try constant(type.width == 2 ? .long(-1) : .int(-1), type)
        instructions.append(.binary(.bitwiseXor, source, bits, result))
        return JVMIntrinsicResult(value: result)
    }

    private func emitScalarBinaryMember(
        _ op: BinaryOp, receiver: JVMValue, argument: ExprID, resultType: JVMValueType
    ) throws -> JVMIntrinsicResult {
        let result = try value(resultType)
        let source = try convert(receiver, to: resultType)
        let argumentType: JVMValueType = [.shl, .shr, .ushr].contains(op) ? .int : resultType
        let operand = try convert(requireValue(argument), to: argumentType)
        instructions.append(.binary(op, source, operand, result))
        return JVMIntrinsicResult(value: result)
    }

    func charNumericConversionTarget(_ symbolID: SymbolID, args: [CallArgument]) throws -> JVMValueType? {
        guard args.isEmpty,
              let symbol = program.sema.symbols.symbol(symbolID),
              let signature = program.sema.symbols.functionSignature(for: symbolID),
              signature.parameterTypes.isEmpty,
              let receiverType = signature.receiverType,
              try program.type(receiverType) == .char else { return nil }
        let name = context.interner.resolve(symbol.name)
        guard symbol.fqName.map(context.interner.resolve) == ["kotlin", name],
              let target = Self.numericConversions[name],
              [.byte, .short, .long].contains(target) else { return nil }
        return target
    }

    func charFromCode(_ input: JVMValue) throws -> JVMValue {
        let code = try convert(input, to: .int), check = try value(.boolean), result = try value(.char)
        let invalid = label(), end = label(), minimum = try constant(.int(0), .int), maximum = try constant(.int(65535), .int)
        instructions += [.binary(.greaterOrEqual, code, minimum, check), .jumpIfFalse(check, invalid), .binary(.lessOrEqual, code, maximum, check), .jumpIfFalse(check, invalid), .copy(code, result)]
        jump(end); mark(invalid)
        let prefix = try constant(.string("Invalid Char code: "), .string)
        let number = try jdkCall("java/lang/String", "valueOf", [.int], .string, arguments: [code])!
        let message = try jdkCall("java/lang/String", "concat", [.string], .string, receiver: prefix, arguments: [number])!
        let error = try constructJDK("java/lang/IllegalArgumentException", parameters: [.string], arguments: [message])
        instructions.append(.throwValue(error)); mark(end)
        return result
    }
    func scalarConstant(_ id: ExprID) throws -> JVMValue? {
        guard case let .memberCall(receiver, name, _, args, _) = arena.expr(id), args.isEmpty,
              let symbol = program.sema.bindings.identifierSymbol(for: receiver),
              let declaration = program.sema.symbols.symbol(symbol) else { return nil }
        let components = declaration.fqName.map { context.interner.resolve($0) }
        let member = context.interner.resolve(name)
        let nonUserOrigin = declaration.declSite.map { context.sourceManager.origin(of: $0.start.file) != .user } ?? false
        let plan: LeanJVMScalarConstant.Plan?
        switch LeanJVMScalarConstant.plan(components: components, member: member, nonUserOrigin: nonUserOrigin) {
        case let .success(selected): plan = selected
        case .failure(.unavailable): throw fail("Lean JVM scalar constant planner is unavailable.")
        }
        guard let plan else { return nil }
        let payload: JVMConstant
        switch plan.form {
        case .int32: payload = .int(Int32(bitPattern: UInt32(truncatingIfNeeded: plan.bits)))
        case .long64: payload = .long(Int64(bitPattern: plan.bits))
        case .float32: payload = .float(Float(bitPattern: UInt32(truncatingIfNeeded: plan.bits)))
        case .double64: payload = .double(Double(bitPattern: plan.bits))
        }
        return try constant(payload, plan.type)
    }

    func scalarMember(_ receiver: ExprID, name: String, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard let rawType = evaluatedOperands[receiver]?.type ?? (try? program.expressionType(receiver)) else { return nil }
        let sourceType = rawType.numericCarrier ?? rawType
        if let binding = program.sema.bindings.callBinding(for: id),
           isCompilerDefinedBooleanNot(binding.chosenCallee, args: args) {
            return try emitBooleanNot(requireValue(receiver))
        }
        if let target = Self.numericConversions[name], sourceType.isNumeric, args.isEmpty {
            return JVMIntrinsicResult(value: try convert(requireValue(receiver), to: target))
        }
        if name == "mod", let result = try numericMod(receiver, sourceType: sourceType, args: args, id: id) {
            return JVMIntrinsicResult(value: result)
        }
        if name == "toString", args.count == 1,
           [.byte, .short, .int, .long, .uint, .ulong, .ubyte, .ushort].contains(sourceType)
        {
            let source = try requireValue(receiver)
            let radix = try convert(requireValue(args[0].expr), to: .int)
            let checkedRadix = try jdkCall("kotlin/text/CharsKt", "checkRadix", [.int], .int, arguments: [radix])!
            let owner: String
            let method: String
            let parameters: [JVMValueType]
            let numericValue: JVMValue
            switch sourceType {
            case .long:
                owner = "java/lang/Long"; method = "toString"; parameters = [.long, .int]; numericValue = try convert(source, to: .long)
            case .ulong:
                owner = "java/lang/Long"; method = "toUnsignedString"; parameters = [.long, .int]; numericValue = try convert(source, to: .long)
            case .uint:
                owner = "java/lang/Integer"; method = "toUnsignedString"; parameters = [.int, .int]; numericValue = try convert(source, to: .int)
            case .ubyte, .ushort:
                let mask = sourceType == .ubyte ? 0xff : 0xffff
                let normalized = try value(.int)
                instructions.append(.binary(.bitwiseAnd, try convert(source, to: .int), try constant(.int(Int32(mask)), .int), normalized))
                owner = "java/lang/Integer"; method = "toString"; parameters = [.int, .int]; numericValue = normalized
            default:
                owner = "java/lang/Integer"; method = "toString"; parameters = [.int, .int]; numericValue = try convert(source, to: .int)
            }
            return JVMIntrinsicResult(value: try jdkCall(owner, method, parameters, .string, arguments: [numericValue, checkedRadix]))
        }
        if sourceType == .char, name == "code", args.isEmpty {
            return JVMIntrinsicResult(value: try convert(requireValue(receiver), to: .int))
        }
        if sourceType == .char, name == "plus", args.count == 1, try program.expressionType(id).isText {
            let source = try requireValue(receiver)
            guard let argument = try stringPart(args[0].expr) else { throw JVMTerminatedExpression() }
            return JVMIntrinsicResult(value: try concatenate(source, argument))
        }
        if sourceType.isNumeric || sourceType == .boolean {
            let object: JVMValueType = .reference("java/lang/Object", nullable: true)
            if rawType.isNullable {
                // Nullable receivers reach Any?.hashCode/toString/equals, which
                // are null-safe; the boxed value must not be unboxed here.
                if name == "hashCode", args.isEmpty {
                    let source = try requireValue(receiver)
                    return JVMIntrinsicResult(value: try jdkCall("java/util/Objects", "hashCode", [object], .int, arguments: [source]))
                }
                if name == "toString", args.isEmpty {
                    let source = try requireValue(receiver)
                    return JVMIntrinsicResult(value: try jdkCall("java/util/Objects", "toString", [object], .string, arguments: [source]))
                }
            }
            if name == "equals", args.count == 1 {
                let source = try requireValue(receiver), argument = try requireValue(args[0].expr)
                return JVMIntrinsicResult(value: try jdkCall("java/util/Objects", "equals", [object, object], .boolean, arguments: [source, argument]))
            }
            if name == "toString", args.isEmpty {
                let source = try requireValue(receiver)
                if let owner = sourceType.unsignedName {
                    return JVMIntrinsicResult(value: try jdkCall(owner, "toString-impl", [sourceType], .string, arguments: [source]))
                }
                return JVMIntrinsicResult(value: try jdkCall("java/lang/String", "valueOf", [sourceType.stringParameter], .string, arguments: [source]))
            }
            if name == "hashCode", args.isEmpty {
                let source = try requireValue(receiver)
                return JVMIntrinsicResult(value: try jdkCall(sourceType.boxName!, sourceType.unsignedName == nil ? "hashCode" : "hashCode-impl", [sourceType], .int, arguments: [source]))
            }
            if name == "compareTo", args.count == 1 {
                let source = try requireValue(receiver), argument = try requireValue(args[0].expr)
                let type = try numericType(source.type, argument.type)
                let unsigned = type.unsignedName != nil
                let owner = type.stackType == .long ? "java/lang/Long" : (type == .float ? "java/lang/Float" : (type == .double ? "java/lang/Double" : "java/lang/Integer"))
                let parameter = type.stackType
                return JVMIntrinsicResult(value: try jdkCall(owner, unsigned ? "compareUnsigned" : "compare", [parameter, parameter], .int, arguments: [convert(source, to: type), convert(argument, to: type)]))
            }
            if name == "inv", args.isEmpty {
                return try emitIntegralInverse(requireValue(receiver), type: sourceType)
            }
            if let op = Self.scalarBinaryOperations[name], args.count == 1 {
                let resultType: JVMValueType
                if case .safeMemberCall = arena.expr(id), let semantic = program.sema.bindings.exprType(for: id) {
                    resultType = try program.type(program.sema.types.makeNonNullable(semantic))
                } else { resultType = try program.expressionType(id) }
                return try emitScalarBinaryMember(op, receiver: requireValue(receiver), argument: args[0].expr, resultType: resultType)
            }
        }
        return nil
    }
}
