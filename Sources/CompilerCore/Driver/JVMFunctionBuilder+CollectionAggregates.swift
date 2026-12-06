import Foundation

struct JVMCollectionAggregateEmissionPlan {
    let elementType: JVMValueType
    let accumulatorType: JVMValueType
    let usesCounter: Bool
    let emptyAverageIsNaN: Bool

    init?(plan: JVMCollectionAggregatePlan) {
        guard plan.selection == .numericAggregate,
              let elementType = plan.elementType?.jvmValueType,
              let accumulatorType = plan.accumulatorType?.jvmValueType
        else { return nil }
        self.elementType = elementType
        self.accumulatorType = accumulatorType
        self.usesCounter = plan.usesCounter
        self.emptyAverageIsNaN = plan.emptyAverageIsNaN
    }

    var initialAccumulator: JVMConstant {
        switch accumulatorType {
        case .long, .ulong: .long(0)
        case .float: .float(0)
        case .double: .double(0)
        default: .int(0)
        }
    }
}

extension JVMFunctionBuilder {
    func collectionAggregateMember(_ receiverID: ExprID, name: String, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        let operation = JVMCollectionAggregateOperation(member: name)
        var facts = JVMCollectionAggregateFacts(operation: operation)
        facts.argumentCount = args.count
        facts.firstArgumentIsSpread = args.first?.isSpread ?? false
        facts.isExtension = collectionCallIsExtension(id)

        if operation == .runningReduce, args.count == 1, !args[0].isSpread,
           let receiverType = program.sema.bindings.exprType(for: receiverID),
           let owner = try program.type(receiverType).referenceName {
            facts.typeOwner = JVMCollectionAggregateOwner(referenceName: owner)
        }
        if (operation == .sum || operation == .average), args.isEmpty,
           let receiverType = program.sema.bindings.exprType(for: receiverID) {
            facts.expressionOwner = JVMCollectionAggregateOwner(
                referenceName: try program.expressionType(receiverID).referenceName
            )
            let elementFacts = LeanJVMCollectionAggregatePlanner.elementFacts(
                receiverType: receiverType,
                types: program.sema.types
            )
            facts.projection = elementFacts.projection
            facts.elementType = elementFacts.elementType
            facts.elementNullability = elementFacts.elementNullability
            facts.primitiveNullability = elementFacts.primitiveNullability
        }
        if operation == .runningReduce, args.count == 1 {
            facts.callbackShape = JVMCollectionAggregateCallbackShape(functionType(args[0].expr))
        }

        guard let plan = LeanJVMCollectionAggregatePlanner.plan(facts) else { return nil }
        switch plan.selection {
        case .none:
            return nil
        case .runningReduce:
            if plan.callbackRejected {
                throw fail("JVM Iterable runningReduce requires a two-argument callback.", id)
            }
            guard let signature = functionType(args[0].expr), signature.params.count == 2 else {
                throw fail("JVM Iterable runningReduce requires a two-argument callback.", id)
            }
            return try iterableRunningReduce(receiverID, callback: args[0].expr, signature: signature, id: id)
        case .numericAggregate:
            return try numericCollectionAggregate(receiverID, plan: plan, id: id)
        }
    }

    private func numericCollectionAggregate(
        _ receiverID: ExprID,
        plan: JVMCollectionAggregatePlan,
        id: ExprID
    ) throws -> JVMIntrinsicResult? {
        guard let emissionPlan = JVMCollectionAggregateEmissionPlan(plan: plan) else { return nil }
        let elementType = emissionPlan.elementType
        let accumulatorType = emissionPlan.accumulatorType

        let collection = try convert(requireValue(receiverID), to: .reference("java/lang/Iterable", nullable: false))
        let iteratorType: JVMValueType = .reference("java/util/Iterator", nullable: false)
        guard let iterator = try jdkCall("java/lang/Iterable", "iterator", [], iteratorType, receiver: collection, interface: true) else { return nil }
        let accumulator = try value(accumulatorType)
        instructions.append(.constant(emissionPlan.initialAccumulator, accumulator))
        let count = emissionPlan.usesCounter ? try constant(.int(0), .int) : nil
        let loop = label(), end = label()
        mark(loop)
        guard let hasNext = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true) else { return nil }
        instructions.append(.jumpIfFalse(hasNext, end))
        guard let boxedElement = try jdkCall(
            "java/util/Iterator", "next", [], .reference("java/lang/Object", nullable: true),
            receiver: iterator, interface: true
        ) else { return nil }
        let rawValue = try aggregateElement(boxedElement, type: elementType)
        let term = try convert(rawValue, to: accumulatorType)
        let next = try value(accumulatorType)
        instructions.append(.binary(.add, accumulator, term, next))
        instructions.append(.copy(next, accumulator))
        if let count {
            let incremented = try value(.int)
            instructions.append(.binary(.add, count, try constant(.int(1), .int), incremented))
            instructions.append(.copy(incremented, count))
        }
        jump(loop)
        mark(end)

        if let count {
            let result = try value(.double)
            if emissionPlan.emptyAverageIsNaN {
                let isEmpty = try value(.boolean)
                instructions.append(.binary(.equal, count, try constant(.int(0), .int), isEmpty))
                let divide = label(), done = label()
                instructions.append(.jumpIfFalse(isEmpty, divide))
                instructions.append(.constant(.double(.nan), result))
                jump(done)
                mark(divide)
                let divisor = try convert(count, to: .double)
                let average = try value(.double)
                instructions.append(.binary(.divide, accumulator, divisor, average))
                instructions.append(.copy(average, result))
                mark(done)
            } else {
                let divisor = try convert(count, to: .double)
                instructions.append(.binary(.divide, accumulator, divisor, result))
            }
            return JVMIntrinsicResult(value: try convert(result, to: program.expressionType(id)))
        }
        return JVMIntrinsicResult(value: try convert(accumulator, to: program.expressionType(id)))
    }

    private func iterableRunningReduce(_ receiverID: ExprID, callback: ExprID, signature: FunctionType, id: ExprID) throws -> JVMIntrinsicResult {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let iterableType = JVMValueType.reference("java/lang/Iterable", nullable: false)
        let iterable = try convert(requireValue(receiverID), to: iterableType)
        let operation = try requireValue(callback)
        let iterator = try jdkCall(
            "java/lang/Iterable", "iterator", [],
            .reference("java/util/Iterator", nullable: false),
            receiver: iterable,
            interface: true
        )!
        let resultType = try program.expressionType(id)
        let result = try value(resultType)
        let accumulatorType = try program.type(signature.params[0])
        let accumulator = try value(accumulatorType)
        let hasFirst = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
        let empty = label(), loop = label(), finished = label(), done = label()
        instructions.append(.jumpIfFalse(hasFirst, empty))

        let first = try jdkCall("java/util/Iterator", "next", [], object, receiver: iterator, interface: true)!
        instructions.append(.copy(try convert(first, to: accumulatorType), accumulator))
        let values = try constructJDK("java/util/ArrayList")
        _ = try jdkCall("java/util/ArrayList", "add", [object], .boolean, receiver: values, arguments: [accumulator])
        jump(loop)

        mark(loop)
        let hasNext = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
        instructions.append(.jumpIfFalse(hasNext, finished))
        let element = try jdkCall("java/util/Iterator", "next", [], object, receiver: iterator, interface: true)!
        guard let next = try invoke(operation, signature: signature, arguments: [accumulator, element], resultType: accumulatorType) else {
            throw fail("JVM Iterable runningReduce callback must return a value.", id)
        }
        instructions.append(.copy(try convert(next, to: accumulatorType), accumulator))
        _ = try jdkCall("java/util/ArrayList", "add", [object], .boolean, receiver: values, arguments: [accumulator])
        jump(loop)

        mark(finished)
        instructions.append(.copy(try convert(values, to: resultType), result))
        jump(done)

        mark(empty)
        guard let emptyValues = try jdkCall(
            "java/util/Collections", "emptyList", [],
            .reference("java/util/List", nullable: false),
            resolved: resultType
        ) else { throw fail("JVM Iterable runningReduce could not produce an empty list.", id) }
        instructions.append(.copy(emptyValues, result))
        mark(done)
        return JVMIntrinsicResult(value: result)
    }

    private func aggregateElement(_ source: JVMValue, type: JVMValueType) throws -> JVMValue {
        if let unsignedOwner = type.unsignedName {
            let boxed = try convert(source, to: .reference(unsignedOwner, nullable: false))
            guard let value = try jdkCall(unsignedOwner, "unbox-impl", [], type, receiver: boxed) else {
                throw fail("JVM unsigned collection aggregate did not produce a value.")
            }
            return value
        }
        let method: String
        switch type {
        case .byte: method = "byteValue"
        case .short: method = "shortValue"
        case .int: method = "intValue"
        case .long: method = "longValue"
        case .float: method = "floatValue"
        case .double: method = "doubleValue"
        default: throw fail("Unsupported JVM numeric collection element.")
        }
        let number = try convert(source, to: .reference("java/lang/Number", nullable: false))
        guard let value = try jdkCall("java/lang/Number", method, [], type, receiver: number) else {
            throw fail("JVM collection aggregate conversion did not produce a value.")
        }
        return value
    }

}
