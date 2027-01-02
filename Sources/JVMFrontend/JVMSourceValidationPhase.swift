import Foundation
import CompilerCore
import JVMFrontendSyntax

package final class JVMSourceValidationPhase: CompilerPhase {
    package static let name = JVMSourceValidation.phaseName

    package init() {}

    package func run(_ ctx: CompilationContext) throws {
        let services = JVMSourceValidationServices.make(in: ctx)
        JVMSourceValidation.run(
            files: ctx.tokensByFile, services: services,
            isUserSource: { ctx.sourceManager.origin(of: $0) == .user },
            reportError: { code, message, range in ctx.diagnostics.error(code, message, range: range) }
        )
    }
}
