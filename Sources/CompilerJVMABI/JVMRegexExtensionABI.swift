extension JVMForeignMethod {
    /// Physical member shape for the existing catalog Regex extension adapter.
    /// The caller retains source eligibility and loaded-member authority.
    package var regexExtensionMember: JVMForeignMethod {
        let sequence = JVMValueType.reference("java/lang/CharSequence", nullable: false)
        let memberParameters = [sequence] + parameters.dropFirst(2)
        let memberName = name == "contains" ? "containsMatchIn" : name
        return JVMForeignMethod(owner: "kotlin/text/Regex", name: memberName,
            descriptor: "(" + memberParameters.map(\.descriptor).joined() + ")" + result.descriptor,
            parameters: memberParameters, result: result, isStatic: false,
            isInterface: false, isAbstract: false)
    }
}
