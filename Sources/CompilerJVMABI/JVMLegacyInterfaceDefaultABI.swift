// Exact physical DefaultImpls match only; caller retains classfile ownership checks.
extension JVMClassInfo {
    package func legacyInterfaceDefault(for method: JVMForeignMethod, owner: String) -> JVMForeignMethod? {
        let parameters = [JVMValueType.reference(owner, nullable: false)] + method.parameters
        let descriptor = "(" + parameters.map(\.descriptor).joined() + ")" + method.result.descriptor
        let matches = methods.filter {
            $0.owner == name && $0.isStatic && !$0.isAbstract && $0.name == method.name && $0.descriptor == descriptor
        }
        return matches.count == 1 ? matches.first : nil
    }
}
