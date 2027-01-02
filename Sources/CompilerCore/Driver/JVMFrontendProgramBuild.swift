import Foundation

/// Core still owns the AST/Sema-dependent program builder and the existing
/// synchronous large-stack worker. The caller owns phase diagnostics and
/// publishes the completed program only after the worker returns.
package enum JVMFrontendProgramBuild {
    package static func build(in ctx: CompilationContext) throws -> JVMProgram {
        // Recursive AST emission needs the same stack headroom as Native KIR
        // lowering, including when invoked from a cooperative-pool thread.
        let work = JVMFrontendWork(context: ctx)
        return try LargeStackExecutor.run { try work.build() }
    }
}

/// The caller exclusively owns the context until the large-stack worker joins.
private final class JVMFrontendWork: @unchecked Sendable {
    let context: CompilationContext
    init(context: CompilationContext) { self.context = context }
    func build() throws -> JVMProgram { try JVMProgramBuilder(context: context).build() }
}
