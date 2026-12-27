#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct CompilerPositiveIntFlagTests {
    private func options(_ flags: [String]) -> CompilerOptions {
        CompilerOptions(
            moduleName: "PositiveIntFlags", inputs: [], outputPath: "/dev/null",
            emit: .object, target: .hostDefault(), frontendFlags: flags,
            includeStdlib: false
        )
    }

    @Test
    func firstValidPositiveValueWinsForAllThreeFlags() {
        let overflow = "\(Int.max)0"
        let invalid = ["", "0", "-1", " 3", "3 ", "x", overflow]
        let prefixes = ["jobs=", "codegen-jobs=", "codegen-partition-instructions="]
        let flags = prefixes.flatMap { prefix in invalid.map { prefix + $0 } }
        let parsed = options(flags + [
            "jobs=0003", "jobs=9",
            "codegen-jobs=+2", "codegen-jobs=1",
            "codegen-partition-instructions=\(Int.max)", "codegen-partition-instructions=1",
            "codegen-parallel",
        ])
        #expect(parsed.frontendJobs == 3)
        #expect(parsed.codegenWorkers == 2)
        #expect(parsed.codegenPartitionInstructions == Int.max)

        let defaults = options(flags + ["codegen-parallel"])
        #expect(defaults.frontendJobs == CompilerOptions.defaultFrontendJobs)
        #expect(defaults.codegenWorkers == CompilerOptions.defaultFrontendJobs)
        #expect(defaults.codegenPartitionInstructions == CompilerOptions.defaultCodegenPartitionInstructions)
    }

    @Test
    func workerCapNeverEnablesParallelCodegenOrExceedsFrontendJobs() {
        #expect(options(["jobs=3", "codegen-jobs=2"]).codegenWorkers == 1)
        #expect(options(["jobs=3", "codegen-jobs=2", "codegen-parallel=true"]).codegenWorkers == 1)
        #expect(options(["jobs=3", "codegen-jobs=9", "codegen-parallel"]).codegenWorkers == 3)
        #expect(options(["jobs=3", "codegen-parallel"]).codegenWorkers == 3)
        #expect(options(["jobs=1", "codegen-jobs=9", "codegen-parallel"]).codegenWorkers == 1)
        let unrelated = options(["xjobs=7", " jobs=7", "jobs:7", "codegen-partition-instructions:4"])
        #expect(unrelated.frontendJobs == CompilerOptions.defaultFrontendJobs)
        #expect(unrelated.codegenPartitionInstructions == CompilerOptions.defaultCodegenPartitionInstructions)
        #expect(unrelated.codegenWorkers == 1)
    }
}
#endif
