
extension CallTypeChecker {
    func tryCommonMemberCallFallbacks(
        _ request: MemberCallInferenceRequest,
        isClassNameReceiver: Bool,
        admitNominalIterableReceiver: Bool,
        locals: inout LocalBindings
    ) -> TypeID? {
        // Both ordinary-resolution paths share this fixed compatibility order.
        if let fallbackType = tryCollectionMemberFallback(
            request.id,
            calleeName: request.calleeName,
            isClassNameReceiver: isClassNameReceiver,
            safeCall: request.safeCall,
            receiverID: request.receiverID,
            args: request.args,
            explicitTypeArgs: request.explicitTypeArgs,
            ctx: request.ctx,
            expectedType: request.expectedType,
            admitNominalIterableReceiver: admitNominalIterableReceiver,
            locals: &locals
        ) {
            return fallbackType
        }
        return tryRangeMemberFallback(
            request.id,
            calleeName: request.calleeName,
            isClassNameReceiver: isClassNameReceiver,
            safeCall: request.safeCall,
            receiverID: request.receiverID,
            args: request.args,
            explicitTypeArgs: request.explicitTypeArgs,
            ctx: request.ctx,
            locals: &locals
        )
    }

}
