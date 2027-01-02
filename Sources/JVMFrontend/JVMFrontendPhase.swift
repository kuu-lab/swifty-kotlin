import Foundation
import CompilerCore

package final class JVMFrontendPhase: CompilerPhase {
    package static let name = "JVMFrontend"

    package init() {}

    package func run(_ ctx: CompilationContext) throws {
        do {
            ctx.installJVMFrontendProgram(try JVMFrontendProgramBuild.build(in: ctx))
        } catch let error as JVMFrontendError {
            ctx.diagnostics.error("KSWIFTK-JVM-0001", error.message, range: error.range)
        }
    }
}
