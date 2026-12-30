/// A built-in plugin may contribute JVM declarations at the existing nominal
/// generation stages. The program builder owns order, not the plugin's policy.
protocol JVMGeneratedDeclarationContribution {
    func prepare() throws
    func members(for plan: JVMClassPlan) throws -> [JVMFunction]
    func nestedNames(for plan: JVMClassPlan) -> [String]
    func additionalClasses(for plan: JVMClassPlan) throws -> [JVMClass]
    func enumMembers(for plan: JVMClassPlan) throws -> [JVMFunction]
    func unsupportedLocalDiagnostic(named name: InternedString) -> String?
}

struct JVMGeneratedDeclarations {
    private let contributions: [any JVMGeneratedDeclarationContribution]

    init(program: JVMProgramBuilder) {
        // Existing built-ins are the only JVM-generation authority. Dynamic
        // classpath plugins must not gain a new execution path here.
        contributions = CompilerPluginRegistry.builtins.compactMap { $0.jvmGeneratedDeclarations(in: program) }
    }

    func prepare() throws {
        for contribution in contributions { try contribution.prepare() }
    }

    func members(for plan: JVMClassPlan) throws -> [JVMFunction] {
        try contributions.flatMap { try $0.members(for: plan) }
    }

    func nestedNames(for plan: JVMClassPlan) -> [String] {
        contributions.flatMap { $0.nestedNames(for: plan) }
    }

    func additionalClasses(for plan: JVMClassPlan) throws -> [JVMClass] {
        try contributions.flatMap { try $0.additionalClasses(for: plan) }
    }

    func enumMembers(for plan: JVMClassPlan) throws -> [JVMFunction] {
        try contributions.flatMap { try $0.enumMembers(for: plan) }
    }

    func unsupportedLocalDiagnostic(named name: InternedString) -> String? {
        for contribution in contributions {
            if let message = contribution.unsupportedLocalDiagnostic(named: name) { return message }
        }
        return nil
    }
}
