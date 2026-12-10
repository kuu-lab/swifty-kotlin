extension CallTypeChecker {
    static func jvmSequenceAggregateResultType(
        member: String,
        elementType: TypeID,
        sema: SemaModule
    ) -> TypeID? {
        guard case let .primitive(primitive, .nonNull) = sema.types.kind(of: elementType) else { return nil }
        guard let plan = LeanJVMSequenceAggregatePlanner.plan(
            member: member,
            projection: .typed,
            element: JVMSequenceAggregateElementKind(primitive)
        ) else { return nil }
        return plan.resultType.semaType(in: sema.types)
    }

}
