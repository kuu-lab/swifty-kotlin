extension JVMFunctionBuilder {
    func compoundInstruction(_ op: BinaryOp, _ left: JVMValue, _ right: JVMValue, _ result: JVMValue) throws {
        if op == .add && result.type.isText {
            instructions.append(.copy(try convert(concatenate(left, right), to: result.type), result)); return
        }
        let type = try numericType(left.type, right.type)
        instructions.append(.binary(op, try convert(left, to: type), try convert(right, to: type), result))
    }
    func permitsCompound(_ target: JVMValueType, _ argument: JVMValueType) throws -> Bool {
        if target.isText { return true }
        if [.byte, .short, .char, .ubyte, .ushort].contains(target), argument.stackType == .int { return true }
        return try numericType(target, argument) == target
    }
    func numericType(_ a: JVMValueType, _ b: JVMValueType) throws -> JVMValueType {
        guard let a = a.numericCarrier, let b = b.numericCarrier else { throw fail("JVM arithmetic/comparison requires numeric operands.") }
        if a == .char && b == .char { return .char }
        if a.unsignedName != nil || b.unsignedName != nil { return a == .ulong || b == .ulong ? .ulong : .uint }
        return [.double, .float, .long].first { $0 == a || $0 == b } ?? .int
    }

    func binary(_ op: BinaryOp, _ lhs: ExprID, _ rhs: ExprID, _ id: ExprID) throws -> JVMValue? {
        if op == .step {
            if let symbol = program.sema.bindings.callBinding(for: id)?.chosenCallee,
               program.inlineDeclarations[symbol] != nil || program.references[symbol] != nil || program.methods[symbol] != nil {
                let args = [CallArgument(expr: rhs)]
                if let call = try inlineCall(args, receiver: lhs, id: id)
                    ?? sourceCall(args, receiver: lhs, id: id) { return call.value }
            }
            guard let result = try rangeStepCall(receiver: lhs, step: rhs) else {
                throw fail("JVM step expressions currently support Int, Long, and Char progressions.", id)
            }
            return result
        }
        if op == .rangeTo {
            if let symbol = program.sema.bindings.callBinding(for: id)?.chosenCallee,
               program.inlineDeclarations[symbol] != nil || program.references[symbol] != nil || program.methods[symbol] != nil || program.textLibraryMethods[symbol] != nil {
                let args = [CallArgument(expr: rhs)]
                if let call = try inlineCall(args, receiver: lhs, id: id)
                    ?? sourceCall(args, receiver: lhs, id: id)
                    ?? textLibraryCall(args, receiver: lhs, id: id) { return call.value }
            }
            let lower = try requireValue(lhs), upper = try requireValue(rhs)
            if lower.type == .double, upper.type == .double {
                // Kotlin's concrete floating range classes are package-private;
                // construct them through the public stdlib facade.
                return try jdkCall(
                    "kotlin/ranges/RangesKt", "rangeTo", [.double, .double],
                    .reference("kotlin/ranges/ClosedFloatingPointRange", nullable: false),
                    arguments: [lower, upper]
                )
            }
            if lower.type == .float, upper.type == .float {
                return try jdkCall(
                    "kotlin/ranges/RangesKt", "rangeTo", [.float, .float],
                    .reference("kotlin/ranges/ClosedFloatingPointRange", nullable: false),
                    arguments: [lower, upper]
                )
            }
            let rangeType = try program.expressionType(id)
            let rangeClass: String
            let elementType: JVMValueType
            switch rangeType.referenceName {
            case "kotlin/ranges/IntRange":
                rangeClass = "kotlin/ranges/IntRange"
                elementType = .int
            case "kotlin/ranges/LongRange":
                rangeClass = "kotlin/ranges/LongRange"
                elementType = .long
            case "kotlin/ranges/CharRange":
                rangeClass = "kotlin/ranges/CharRange"
                elementType = .char
            default:
                throw fail("JVM range expressions currently support IntRange, LongRange, CharRange, and floating-point ranges.", id)
            }
            return try constructJDK(
                rangeClass,
                parameters: [elementType, elementType],
                arguments: [try convert(lower, to: elementType), try convert(upper, to: elementType)]
            )
        }
        if op == .rangeUntil {
            if let symbol = program.sema.bindings.callBinding(for: id)?.chosenCallee,
               program.inlineDeclarations[symbol] != nil || program.references[symbol] != nil || program.methods[symbol] != nil {
                let args = [CallArgument(expr: rhs)]
                if let call = try inlineCall(args, receiver: lhs, id: id)
                    ?? sourceCall(args, receiver: lhs, id: id) { return call.value }
            }
            let lower = try requireValue(lhs), upper = try requireValue(rhs)
            let rangeType = try program.expressionType(id)
            let rangeClass: String
            let elementType: JVMValueType
            let minimum: JVMConstant
            let one: JVMConstant
            let zero: JVMConstant
            switch rangeType.referenceName {
            case "kotlin/ranges/IntRange" where lower.type == .int && upper.type == .int:
                rangeClass = "kotlin/ranges/IntRange"
                elementType = .int
                minimum = .int(Int32.min)
                one = .int(1)
                zero = .int(0)
            case "kotlin/ranges/LongRange"
                where [.byte, .short, .int, .long].contains(lower.type)
                    && [.byte, .short, .int, .long].contains(upper.type):
                rangeClass = "kotlin/ranges/LongRange"
                elementType = .long
                minimum = .long(Int64.min)
                one = .long(1)
                zero = .long(0)
            default:
                throw fail("JVM rangeUntil expressions currently require signed integral operands and a matching IntRange or LongRange.", id)
            }
            let first = try convert(lower, to: elementType)
            let exclusiveEnd = try convert(upper, to: elementType)
            let result = try value(rangeType)
            let empty = label(), done = label()
            let isMinimum = try value(.boolean)
            instructions.append(.binary(.equal, exclusiveEnd, try constant(minimum, elementType), isMinimum))
            instructions.append(.jumpIfFalse(isMinimum, empty))
            let emptyRange = try constructJDK(
                rangeClass, parameters: [elementType, elementType],
                arguments: [try constant(one, elementType), try constant(zero, elementType)]
            )
            instructions.append(.copy(emptyRange, result))
            jump(done)

            mark(empty)
            let inclusiveEnd = try value(elementType)
            instructions.append(.binary(.subtract, exclusiveEnd, try constant(one, elementType), inclusiveEnd))
            let range = try constructJDK(
                rangeClass, parameters: [elementType, elementType],
                arguments: [first, inclusiveEnd]
            )
            instructions.append(.copy(range, result))
            mark(done)
            return result
        }
        if op == .downTo {
            if let symbol = program.sema.bindings.callBinding(for: id)?.chosenCallee,
               program.inlineDeclarations[symbol] != nil || program.references[symbol] != nil || program.methods[symbol] != nil {
                let args = [CallArgument(expr: rhs)]
                if let call = try inlineCall(args, receiver: lhs, id: id)
                    ?? sourceCall(args, receiver: lhs, id: id) { return call.value }
            }
            let first = try requireValue(lhs), last = try requireValue(rhs)
            let signedOperands: Set<JVMValueType> = [.byte, .short, .int, .long]
            guard signedOperands.contains(first.type), signedOperands.contains(last.type) else {
                throw fail("JVM downTo expressions currently require signed integer operands.", id)
            }
            let element: JVMValueType = first.type == .long || last.type == .long ? .long : .int
            let owner = element == .long ? "kotlin/ranges/LongProgression" : "kotlin/ranges/IntProgression"
            let progression: JVMValueType = .reference(owner, nullable: false)
            let companionType: JVMValueType = .reference(owner + "$Companion", nullable: false)
            let companion = try value(companionType)
            instructions.append(.getStatic(
                JVMField(owner: owner, name: "Companion", type: companionType, access: 0x19),
                companion
            ))
            return try jdkCall(
                owner + "$Companion",
                "fromClosedRange",
                [element, element, element],
                progression,
                receiver: companion,
                arguments: [
                    try convert(first, to: element), try convert(last, to: element),
                    try (element == .long ? constant(.long(-1), .long) : constant(.int(-1), .int)),
                ]
            )
        }
        if [.add, .subtract, .multiply, .divide, .modulo].contains(op) {
            let args = [CallArgument(expr: rhs)]
            if let call = try inlineCall(args, receiver: lhs, id: id)
                ?? sourceCall(args, receiver: lhs, id: id) { return call.value }
            if let call = try textLibraryCall(args, receiver: lhs, id: id) { return call.value }
        }
        let ordering = [BinaryOp.lessThan, .lessOrEqual, .greaterThan, .greaterOrEqual].contains(op)
        if ordering {
            let args = [CallArgument(expr: rhs)]
            if let call = try inlineCall(args, receiver: lhs, id: id, expectedResult: .int)
                ?? sourceCall(args, receiver: lhs, id: id, expectedResult: .int)
                ?? nominalCall(id, receiver: lhs, name: "compareTo", args: args), let compared = call.value {
                let result = try value(.boolean)
                instructions.append(.binary(op, compared, try constant(.int(0), .int), result)); return result
            }
        }
        let left = try requireValue(lhs)
        if op == .elvis {
            let type = try program.expressionType(id)
            // An unboxed value cannot take the null edge.
            guard left.type.referenceName != nil else { return try convert(left, to: type) }
            let result = try value(type), fallback = label(), end = label()
            let null = try constant(.null, .reference("java/lang/Object", nullable: true)), check = try value(.boolean)
            instructions.append(.referenceCompare(.notEqual, left, null, check)); instructions.append(.jumpIfFalse(check, fallback))
            instructions.append(.copy(try convert(left, to: type), result)); jump(end)
            mark(fallback)
            let right = try expression(rhs)
            if !terminated {
                guard let right else { throw fail("JVM elvis fallback must produce a value.", id) }
                instructions.append(.copy(try convert(right, to: type), result))
            }
            mark(end); return result
        }
        if op == .logicalAnd || op == .logicalOr {
            guard left.type == .boolean else { throw fail("JVM logical operators require Boolean operands.", id) }
            let result = try value(.boolean), short = label(), end = label()
            if op == .logicalAnd { instructions.append(.jumpIfFalse(left, short)) }
            else {
                let negated = try value(.boolean)
                instructions.append(.unary(.not, left, negated)); instructions.append(.jumpIfFalse(negated, short))
            }
            let right = try expression(rhs)
            if !terminated {
                guard let right, right.type == .boolean else { throw fail("JVM logical operators require Boolean operands.", id) }
                instructions.append(.copy(right, result)); jump(end)
            }
            mark(short); instructions.append(.constant(.boolean(op == .logicalOr), result)); mark(end)
            return result
        }
        if op == .add, left.type.referenceName == "java/lang/String" || left.type == .char, try program.expressionType(id) == .string {
            guard let right = try stringPart(rhs) else { return try value(.string) }
            return try concatenate(left, right)
        }
        let right = try requireValue(rhs)
        if op == .add, (try? program.expressionType(id).referenceName) == "kotlin/coroutines/CoroutineContext",
           let contextSymbol = program.sema.symbols.lookup(fqName: ["kotlin", "coroutines", "CoroutineContext"].map(context.interner.intern)),
           let leftType = program.sema.bindings.exprType(for: lhs),
           let rightType = program.sema.bindings.exprType(for: rhs),
           program.sema.types.isSubtype(leftType, program.sema.types.make(.classType(ClassType(classSymbol: contextSymbol)))),
           program.sema.types.isSubtype(rightType, program.sema.types.make(.classType(ClassType(classSymbol: contextSymbol)))) {
            let contextType = JVMValueType.reference("kotlin/coroutines/CoroutineContext", nullable: false)
            return try jdkCall("kotlin/coroutines/CoroutineContext", "plus", [contextType], contextType,
                               receiver: convert(left, to: contextType), arguments: [right], interface: true)
        }
        if ordering, left.type.isText, right.type.isText {
            let compared = try jdkCall("java/lang/String", "compareTo", [.string], .int, receiver: convert(left, to: .string), arguments: [right])!
            let result = try value(.boolean); instructions.append(.binary(op, compared, try constant(.int(0), .int), result)); return result
        }
        if ordering, left.type.numericCarrier == nil, right.type.numericCarrier == nil,
           let binding = program.sema.bindings.callBinding(for: id),
           let method = program.textLibraryMethods[binding.chosenCallee]?.method,
           method.owner == "java/lang/Comparable", method.name == "compareTo" {
            let compared = try jdkCall(method.owner, method.name, method.parameters, .int, receiver: left, arguments: [right], interface: true)!
            let result = try value(.boolean)
            instructions.append(.binary(op, compared, try constant(.int(0), .int), result)); return result
        }
        if ordering, left.type == .boolean, right.type == .boolean {
            let compared = try jdkCall("java/lang/Boolean", "compare", [.boolean, .boolean], .int, arguments: [left, right])!
            let result = try value(.boolean)
            instructions.append(.binary(op, compared, try constant(.int(0), .int), result)); return result
        }
        if op == .identityEqual || op == .notIdentityEqual {
            var operands = [left, right]
            switch operands.filter({ $0.type.referenceName == nil }).count {
            case 1:
                // A non-null primitive operand facing a reference peer boxes
                // through its `valueOf` factory, matching kotlinc's `if_acmp`
                // on the boxed value. Cached wrappers (Integer, Boolean,
                // Byte, Short, Character) converge on the shared box while
                // Double, Float, and unsigned kinds always box fresh.
                for index in operands.indices where operands[index].type.referenceName == nil {
                    guard let boxName = operands[index].type.boxName else { throw fail("JVM identity comparison requires reference operands.", id) }
                    operands[index] = try convert(operands[index], to: .reference(boxName, nullable: false))
                }
                let result = try value(.boolean)
                instructions.append(.referenceCompare(op == .identityEqual ? .equal : .notEqual, operands[0], operands[1], result)); return result
            case 2:
                // Two non-null primitives are value equality — Sema rejects
                // mixed primitive types, and Float/Double keep the IEEE
                // compare path (`dcmpg`/`fcmpg` + `ifeq`).
                guard left.type == right.type, left.type.isNumeric || left.type == .boolean else { throw fail("JVM identity comparison requires reference operands.", id) }
                let result = try value(.boolean)
                instructions.append(.binary(op == .identityEqual ? .equal : .notEqual, left, right, result)); return result
            default:
                let result = try value(.boolean)
                instructions.append(.referenceCompare(op == .identityEqual ? .equal : .notEqual, left, right, result)); return result
            }
        }
        if op == .equal || op == .notEqual {
            guard let equalityPlan = LeanJVMNullableFloatingEquality.plan(op: op, left: left.type, right: right.type) else {
                throw fail("Lean JVM nullable floating equality planner is unavailable.", id)
            }
            if case let .nullableIEEE(primitive, inverted) = equalityPlan {
                return try nullableFloatingEquality(primitive, inverted: inverted, left: left, right: right)
            }
        }
        let comparison = [BinaryOp.equal, .notEqual, .lessThan, .lessOrEqual, .greaterThan, .greaterOrEqual].contains(op)
        guard comparison || [BinaryOp.add, .subtract, .multiply, .divide, .modulo, .bitwiseAnd, .bitwiseOr, .bitwiseXor, .shl, .shr, .ushr].contains(op) else { throw fail("Unsupported JVM binary operator.", id) }
        if comparison, [.equal, .notEqual].contains(op), left.type == right.type,
           left.type == .boolean || left.type == .string {
            let result = try value(.boolean)
            instructions.append(.binary(op, left, right, result)); return result
        }
        if [.equal, .notEqual].contains(op), left.type.referenceName != nil, right.type.referenceName != nil {
            // Equality against a null literal never dispatches to equals.
            if case .nullLiteral = arena.expr(lhs) {
                let result = try value(.boolean); instructions.append(.referenceCompare(op, left, right, result)); return result
            }
            if case .nullLiteral = arena.expr(rhs) {
                let result = try value(.boolean); instructions.append(.referenceCompare(op, left, right, result)); return result
            }
            let result = try value(.boolean)
            instructions.append(.binary(op, left, right, result)); return result
        }
        if [.equal, .notEqual].contains(op), left.type.referenceName != nil || right.type.referenceName != nil {
            let any: JVMValueType = .reference("java/lang/Object", nullable: true)
            let a = try convert(left, to: any), b = try convert(right, to: any), result = try value(.boolean)
            instructions.append(.binary(op, a, b, result)); return result
        }
        guard left.type.numericCarrier != nil, right.type.numericCarrier != nil else {
            throw fail("JVM arithmetic/comparison requires numeric operands (\(left.type.descriptor), \(right.type.descriptor)).", id)
        }
        let promoted = try numericType(left.type, right.type)
        // Arithmetic uses operand width before a contextual result widening.
        // Char comparisons retain Char, while Char subtraction produces Int.
        let type: JVMValueType = !comparison && promoted == .char ? .int : promoted
        let a = try convert(left, to: type), b = try convert(right, to: [.shl, .shr, .ushr].contains(op) ? .int : type)
        let result = try value(comparison ? .boolean : type)
        instructions.append(.binary(op, a, b, result))
        return try comparison ? result : convert(result, to: program.expressionType(id))
    }

    func conditional(_ id: ExprID, _ condition: ExprID, _ thenExpr: ExprID, _ elseExpr: ExprID?, discarded: Bool = false) throws -> JVMValue? {
        let check = try convert(requireValue(condition), to: .boolean)
        let type = try program.expressionType(id)
        let result = discarded || type == .unit ? nil : try value(type)
        let alternate = label(), end = label()
        instructions.append(.jumpIfFalse(check, alternate))
        let yes = try expression(thenExpr, discarded: discarded)
        let yesTerminated = terminated
        if !yesTerminated {
            if let result {
                guard let yes else { throw fail("JVM if branch must produce a value.", id) }
                instructions.append(.copy(try convert(yes, to: type), result))
            }
            jump(end)
        }
        mark(alternate)
        let no = try elseExpr.flatMap { try expression($0, discarded: discarded) }
        let noTerminated = terminated
        if !noTerminated, let result {
            guard let no else { throw fail("JVM value-producing if requires else and two values.", id) }
            instructions.append(.copy(try convert(no, to: type), result))
        }
        if yesTerminated && noTerminated { terminated = true }
        else { mark(end) }
        return result
    }

    func forLoop(
        _ name: InternedString?,
        _ iterable: ExprID,
        _ body: ExprID,
        _ id: ExprID,
        destructuringNames: [InternedString?]? = nil,
        label loopLabel: InternedString? = nil
    ) throws {
        let loopName = name ?? context.interner.intern("__jvm_for_destructuring_\(id.rawValue)")
        if let destructuringNames {
            try sequenceLoop(loopName, iterable, body, id, destructuringNames: destructuringNames, label: loopLabel)
            return
        }
        if case let .binary(op, _, _, _) = arena.expr(iterable), op == .rangeTo,
           program.hasSourceRangeOperator(iterable) {
            try sequenceLoop(loopName, iterable, body, id, label: loopLabel)
            return
        }
        let range: (BinaryOp, ExprID, ExprID)? = switch arena.expr(iterable) {
        case let .binary(op, from, to, _) where [BinaryOp.rangeTo, .rangeUntil, .downTo].contains(op) && program.sema.bindings.isRangeExpr(iterable):
            (op, from, to)
        case let .memberCall(receiver, callee, _, args, _)
            where callee == context.interner.intern("until") && args.count == 1 &&
                !program.hasSourceRangeOperator(iterable) &&
                (try? program.expressionType(iterable).referenceName) == "kotlin/ranges/IntRange":
            (.rangeUntil, receiver, args[0].expr)
        default:
            nil
        }
        guard let (op, from, to) = range else {
            try sequenceLoop(loopName, iterable, body, id, label: loopLabel); return
        }
        let first = try requireValue(from), last = try requireValue(to)
        let type = try numericType(first.type, last.type)
        guard type.stackType == .int || type.stackType == .long else { throw fail("JVM for ranges require integral operands.", id) }
        let induction = try value(type), bound = try value(type)
        instructions.append(.copy(try convert(first, to: type), induction))
        instructions.append(.copy(try convert(last, to: type), bound))
        scopes.append([loopName: Local(value: induction, mutable: false)])
        defer { scopes.removeLast() }
        let test = label(), advance = label(), exit = label()
        mark(test)
        let check = try value(.boolean)
        let comparison: BinaryOp = op == .rangeUntil ? .lessThan : (op == .downTo ? .greaterOrEqual : .lessOrEqual)
        instructions.append(.binary(comparison, induction, bound, check))
        instructions.append(.jumpIfFalse(check, exit))
        loops.append(LoopFrame(label: loopLabel, exit: exit, next: advance, allocationDepth: pendingAllocations.count)); _ = try expression(body, discarded: true); loops.removeLast()
        mark(advance)
        // Test the inclusive terminal element before incrementing. This keeps
        // MAX_VALUE/MIN_VALUE ranges finite even when the next value overflows.
        if op != .rangeUntil {
            let more = try value(.boolean)
            instructions.append(.binary(.notEqual, induction, bound, more))
            instructions.append(.jumpIfFalse(more, exit))
        }
        let one = try constant(type.width == 1 ? .int(1) : .long(1), type)
        let next = try value(type)
        instructions.append(.binary(op == .downTo ? .subtract : .add, induction, one, next))
        instructions.append(.copy(next, induction)); jump(test); mark(exit)
    }

    func mapEntryLoop(
        _ name: InternedString?,
        _ source: JVMValue,
        _ body: ExprID,
        _ id: ExprID,
        destructuringNames: [InternedString?]?,
        label loopLabel: InternedString?
    ) throws {
        let entriesType = JVMValueType.reference("java/util/Set", nullable: false)
        let entries = try jdkCall("java/util/Map", "entrySet", [], entriesType, receiver: source, interface: true)!
        let iteratorType = JVMValueType.reference("java/util/Iterator", nullable: false)
        let iterator = try jdkCall("java/lang/Iterable", "iterator", [], iteratorType, receiver: entries, interface: true)!
        let entryType = JVMValueType.reference("java/util/Map$Entry", nullable: false)
        let entry = try value(entryType)
        let test = label(), advance = label(), exit = label()
        var loopScope: [InternedString: Local] = [:]
        if let name { loopScope[name] = Local(value: entry, mutable: false) }
        scopes.append(loopScope)
        defer { scopes.removeLast() }

        mark(test)
        let hasNext = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
        instructions.append(.jumpIfFalse(hasNext, exit))
        let next = try jdkCall(
            "java/util/Iterator",
            "next",
            [],
            .reference("java/lang/Object", nullable: true),
            receiver: iterator,
            interface: true,
            resolved: entryType
        )!
        instructions.append(.copy(next, entry))
        if let destructuringNames {
            try destructuring(id, names: destructuringNames, mutable: false, object: entry, receiverType: nil)
        }
        loops.append(LoopFrame(label: loopLabel, exit: exit, next: advance, allocationDepth: pendingAllocations.count))
        _ = try expression(body, discarded: true)
        loops.removeLast()
        mark(advance)
        jump(test)
        mark(exit)
    }
}

extension JVMFunctionBuilder {
    /// Emit the null-aware IEEE equality selected by Lean. Values erased to
    /// Any never reach this helper and keep wrapper/Object equality.
    func nullableFloatingEquality(_ primitive: JVMValueType, inverted: Bool, left: JVMValue, right: JVMValue) throws -> JVMValue {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let a = try convert(left, to: object), b = try convert(right, to: object)
        let null = try constant(.null, object), checkA = try value(.boolean), checkB = try value(.boolean)
        let result = try value(.boolean), nullCase = label(), end = label()
        instructions.append(.referenceCompare(.notEqual, a, null, checkA)); instructions.append(.jumpIfFalse(checkA, nullCase))
        instructions.append(.referenceCompare(.notEqual, b, null, checkB)); instructions.append(.jumpIfFalse(checkB, nullCase))
        let x = try convert(a, to: primitive), y = try convert(b, to: primitive)
        instructions.append(.binary(.equal, x, y, result)); jump(end)
        mark(nullCase); instructions.append(.binary(.equal, a, b, result)); mark(end)
        if inverted { instructions.append(.unary(.not, result, result)) }
        return result
    }

    func rangeStepCall(receiver: ExprID, step: ExprID) throws -> JVMValue? {
        let bindings = program.sema.bindings
        let resolvedReceiverType = bindings.exprType(for: receiver).flatMap { try? program.type($0) }
        let resolvedStepType = bindings.exprType(for: step).flatMap { try? program.type($0) }
        let literal: LeanJVMRangeStepPlanner.Literal
        switch arena.expr(step) {
        case let .intLiteral(number, _): literal = .int(number)
        case let .longLiteral(number, _): literal = .long(number)
        default: literal = .other
        }
        guard let plan = LeanJVMRangeStepPlanner.plan(
            receiverType: resolvedReceiverType,
            isCharRangeExpr: bindings.isCharRangeExpr(receiver),
            isUnsignedRangeExpr: bindings.isULongRangeExpr(receiver) || bindings.isUIntRangeExpr(receiver),
            isRangeExpr: bindings.isRangeExpr(receiver),
            stepValueType: resolvedStepType,
            literal: literal
        ) else { return nil }

        let progressionType = JVMValueType.reference("kotlin/ranges/\(plan.progression.referenceName)", nullable: false)
        return try jdkCall(
            "kotlin/ranges/RangesKt",
            "step",
            [progressionType, plan.progression.stepType],
            progressionType,
            arguments: [
                try requireValue(receiver),
                try rangeStepArgument(step, as: plan.progression.stepType, action: plan.argumentAction)
            ]
        )
    }

    func rangeStepArgument(
        _ id: ExprID,
        as type: JVMValueType,
        action: LeanJVMRangeStepPlanner.ArgumentAction
    ) throws -> JVMValue {
        switch action {
        case .convert:
            return try convert(requireValue(id), to: type)
        case .intLiteralAsInt:
            guard case let .intLiteral(number, _) = arena.expr(id) else { throw fail("JVM range step requires an Int value.", id) }
            return try constant(.int(Int32(truncatingIfNeeded: number)), .int)
        case .intLiteralAsLong:
            guard case let .intLiteral(number, _) = arena.expr(id) else { throw fail("JVM range step requires an Int value.", id) }
            return try constant(.long(number), .long)
        case .longLiteralAsLong:
            guard case let .longLiteral(number, _) = arena.expr(id) else { throw fail("JVM range step requires an Int value.", id) }
            return try constant(.long(number), .long)
        case .intLiteralOutOfRange:
            throw fail("JVM range step is outside the Int range.", id)
        case .longLiteralRequiresLong, .valueRequiresInt:
            throw fail("JVM range step requires an Int value.", id)
        case .valueRequiresLong:
            throw fail("JVM range step requires a Long value.", id)
        }
    }
}
