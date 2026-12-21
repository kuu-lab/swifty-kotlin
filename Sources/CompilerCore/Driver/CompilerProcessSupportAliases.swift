import CompilerProcessSupport

public typealias PhaseTimer = CompilerProcessSupport.PhaseTimer
package typealias CommandResult = CompilerProcessSupport.CommandResult
package typealias CommandRunner = CompilerProcessSupport.CommandRunner
package typealias CommandRunnerError = CompilerProcessSupport.CommandRunnerError
package typealias TrustedFileSystem = CompilerProcessSupport.TrustedFileSystem

package func withSubPhaseTiming<Result>(
    _ name: @autoclosure () -> String,
    timer: PhaseTimer?,
    accumulating: Bool = false,
    attributingAccumulationToCurrentSubPhase: Bool = false,
    _ body: () throws -> Result
) rethrows -> Result {
    try CompilerProcessSupport.withSubPhaseTiming(
        name(),
        timer: timer,
        accumulating: accumulating,
        attributingAccumulationToCurrentSubPhase: attributingAccumulationToCurrentSubPhase,
        body
    )
}
