import Foundation

extension JVMFunctionBuilder {
    func sequenceAggregate(_ receiverID: ExprID, member: String, id: ExprID) throws -> JVMValue {
        guard let receiverType = program.sema.bindings.exprType(for: receiverID),
              case let .classType(classType) = program.sema.types.kind(of: receiverType),
              let argument = classType.args.first
        else {
            throw fail("JVM Sequence aggregate requires a numeric element type.", id)
        }
        let projection: JVMSequenceAggregateProjection
        let elementType: TypeID?
        switch argument {
        case let .invariant(type), let .out(type), let .in(type):
            projection = .typed
            elementType = type
        case .star:
            projection = .star
            elementType = nil
        }

        let elementKind: JVMSequenceAggregateElementKind
        if let elementType {
            elementKind = JVMSequenceAggregateElementKind(try program.type(elementType))
        } else {
            elementKind = .unsupported
        }
        guard let plan = LeanJVMSequenceAggregatePlanner.plan(
            member: member,
            projection: projection,
            element: elementKind
        ), let elementType else {
            throw fail("JVM Sequence aggregate requires a numeric element type.", id)
        }
        let element = try program.type(elementType)
        let resultType = try program.expressionType(id)
        let plannedResultType = plan.resultType.jvmValueType
        guard resultType == plannedResultType else {
            throw fail("JVM Sequence aggregate result type does not match its type plan.", id)
        }
        let accumulatorType = plan.accumulatorType.jvmValueType
        let sequence = try convert(
            requireValue(receiverID),
            to: .reference("kotlin/sequences/Sequence", nullable: false)
        )
        let iterator = try jdkCall(
            "kotlin/sequences/Sequence", "iterator", [],
            .reference("java/util/Iterator", nullable: false),
            receiver: sequence, interface: true
        )!
        let sum = try zero(accumulatorType)
        let count = plan.usesCounter ? try zero(.int) : nil
        let test = label(), end = label()
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        mark(test)
        let hasNext = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
        instructions.append(.jumpIfFalse(hasNext, end))
        let item = try jdkCall("java/util/Iterator", "next", [], object, receiver: iterator, interface: true)!
        let unboxed = try convert(item, to: element)
        let number = try convert(unboxed, to: accumulatorType)
        let nextSum = try value(accumulatorType)
        instructions.append(.binary(.add, sum, number, nextSum))
        instructions.append(.copy(nextSum, sum))
        if let count {
            let nextCount = try value(.int)
            instructions.append(.binary(.add, count, try constant(.int(1), .int), nextCount))
            instructions.append(.copy(nextCount, count))
        }
        jump(test)
        mark(end)

        guard plan.usesCounter, let count else { return try convert(sum, to: resultType) }
        let result = try value(resultType)
        if plan.emptyAverageIsNaN {
            let empty = try value(.boolean)
            instructions.append(.binary(.equal, count, try constant(.int(0), .int), empty))
            let divide = label(), merge = label()
            instructions.append(.jumpIfFalse(empty, divide))
            instructions.append(.constant(.double(.nan), result))
            jump(merge)
            mark(divide)
            let denominator = try convert(count, to: .double)
            instructions.append(.binary(.divide, sum, denominator, result))
            mark(merge)
        } else {
            let denominator = try convert(count, to: .double)
            instructions.append(.binary(.divide, sum, denominator, result))
        }
        return result
    }
}
