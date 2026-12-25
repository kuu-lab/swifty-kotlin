
extension CallTypeChecker {
    private enum CommonMemberCallFallback {
        case collection
        case array
        case range
    }

    func tryCommonMemberCallFallbacks(
        _ request: MemberCallInferenceRequest,
        isClassNameReceiver: Bool,
        admitNominalIterableReceiver: Bool,
        locals: inout LocalBindings
    ) -> TypeID? {
        // Both ordinary-resolution paths share this fixed compatibility order.
        let fallbackOrder: [CommonMemberCallFallback] = [.collection, .array, .range]

        for fallback in fallbackOrder {
            let fallbackType: TypeID?
            switch fallback {
            case .collection:
                fallbackType = tryCollectionMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    expectedType: request.expectedType,
                    admitNominalIterableReceiver: admitNominalIterableReceiver,
                    locals: &locals
                )
            case .array:
                fallbackType = tryArrayMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            case .range:
                fallbackType = tryRangeMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            }
            if let fallbackType {
                return fallbackType
            }
        }
        return nil
    }

}
