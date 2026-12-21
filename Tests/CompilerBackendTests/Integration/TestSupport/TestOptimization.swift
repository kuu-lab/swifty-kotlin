import CompilerCore
import Foundation

/// A single optimization level for feature tests. Explicit levels in optimizer
/// regressions are independent of this process-wide default.
enum TestOptimization {
    static var defaultLevel: OptimizationLevel {
        parse(ProcessInfo.processInfo.environment["KSWIFTK_TEST_OPT_LEVEL"])
    }

    static func resolve(emit: EmitMode, explicit: OptimizationLevel?) -> OptimizationLevel {
        explicit ?? (emit.isJVM ? .O0 : defaultLevel)
    }

    static func parse(_ value: String?) -> OptimizationLevel {
        switch value?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "O2": .O2
        default: .O0
        }
    }
}
