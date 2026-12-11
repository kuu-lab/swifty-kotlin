extension JVMFunctionBuilder {
    func implicitExtensionReceiver(_ id: ExprID) -> JVMValue? {
        let bindings = program.sema.bindings
        let memberExtension = bindings.callBinding(for: id).flatMap {
            program.sema.symbols.memberExtensionOwnerSymbol(for: $0.chosenCallee)
        } != nil
        return LeanParser.JVMImplicitReceiver.resolve(memberExtension: memberExtension) { source in
            switch source {
            case .contextual:
                bindings.implicitExtensionReceiver(for: id).flatMap { contextualReceivers[$0] }
            case .outer:
                bindings.implicitReceiverOuterReceiver(for: id).flatMap { contextualReceivers[$0] }
            case .extensionValue:
                extensionValue
            case .thisValue:
                thisValue
            }
        }
    }
}
