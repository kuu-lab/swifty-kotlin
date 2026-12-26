#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeObjectPartitionPlanReceiptTests {
    @Test
    func measuresActualPlannerBucketsWithoutChangingOrder() throws {
        let weights = [0, -2, 1, 10, 2, 4]
        let budget = 4
        let plan = try NativeEmitter.planObjectPartitions(
            weights: weights, workerCount: 2, maxWeightPerPartition: budget
        )
        let original = plan
        var visits: [Int] = []
        let receipt = NativeObjectPartitionPlanReceipt.measure(
            partitions: plan, instructionBudget: budget,
            weightAt: { visits.append($0); return weights[$0] }
        )
        let costs = plan.map { $0.reduce(0) { $0 + max(1, weights[$1]) } }
        #expect(receipt.totalCost == 19)
        #expect(receipt.maxFunctionCost == 10)
        #expect(receipt.minBucketCost == UInt64(costs.min() ?? 0))
        #expect(receipt.maxBucketCost == UInt64(costs.max() ?? 0))
        #expect(receipt.overBudgetBuckets == costs.filter { $0 > budget }.count)
        #expect(visits == plan.flatMap { $0 })
        #expect(plan == original)
        #expect(try NativeEmitter.planObjectPartitions(
            weights: weights, workerCount: 2, maxWeightPerPartition: budget
        ) == original)
        let line = receipt.line(
            target: "x86_64-unknown-linux-gnu", opt: 0, schedule: "parallel",
            bodyWorkers: 2, functions: weights.count, instructionBudget: budget,
            bodyPartitions: plan.count, startupPartitions: 0
        )
        #expect(line.hasPrefix("kswiftk-native-partition-plan\tmode=partitioned\t"))
        #expect(line.contains("bodyPartitions=\(plan.count)"))
        #expect(line.contains("optimizedPartitions=\(plan.count)"))
        #expect(line.contains("totalCost=19"))
        #expect(line.contains("primaryObjects=1"))
        let startupLine = receipt.line(
            target: "x86_64-unknown-linux-gnu", opt: 2, schedule: "parallel",
            bodyWorkers: 2, functions: weights.count, instructionBudget: budget,
            bodyPartitions: plan.count, startupPartitions: 1
        )
        #expect(startupLine.contains("bodyPartitions=\(plan.count)"))
        #expect(startupLine.contains("startupPartitions=1"))
        #expect(startupLine.contains("optimizedPartitions=\(plan.count - 1)"))
    }

    @Test
    func reportsOverflowAndUnavailableRatherThanTrappingOrInventingPlan() throws {
        let weights = [Int.max, Int.max, Int.max]
        let plan = try NativeEmitter.planObjectPartitions(
            weights: weights, workerCount: 1, maxWeightPerPartition: Int.max
        )
        let receipt = NativeObjectPartitionPlanReceipt.measure(
            partitions: plan, instructionBudget: Int.max, weightAt: { weights[$0] }
        )
        #expect(receipt.totalCost == nil)
        #expect(receipt.maxBucketCost == UInt64(Int.max))
        #expect(receipt.overBudgetBuckets == 0)
        let overflow = NativeObjectPartitionPlanReceipt.measure(
            partitions: [[0, 1, 2]], instructionBudget: Int.max, weightAt: { weights[$0] }
        )
        #expect(overflow.totalCost == nil)
        #expect(overflow.minBucketCost == nil)
        #expect(overflow.maxBucketCost == nil)
        #expect(overflow.overBudgetBuckets == 1)
        let empty = NativeObjectPartitionPlanReceipt.measure(partitions: [], instructionBudget: 1) { _ in 0 }
        #expect(empty.totalCost == 0)
        #expect(empty.minBucketCost == 0)
        #expect(empty.maxBucketCost == 0)
        #expect(NativeObjectPartitionPlanReceipt.unavailableLine(
            target: "bad\tname\n", opt: 2, reason: "worker-count"
        ) == "kswiftk-native-partition-plan\tmode=unpartitioned\ttarget=bad%09name%0A\topt=2\treason=worker-count")
    }

    @Test
    func reportingDoesNotChangePartitionedNativeLibraryFiles() throws {
        try withTemporaryFile(contents: """
            inline fun inc(value: Int): Int = value + 1
            inline fun twice(value: Int): Int = value * 2
            fun result(value: Int): Int = inc(twice(value))
            """) { source in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            for opt in [OptimizationLevel.O0, .O2] {
                var trees: [[String: Data]] = []
                for enabled in [false, true] {
                    let output = directory.appendingPathComponent("lib-\(opt.rawValue)-\(enabled)").path
                    let flags = ["jobs=2", "codegen-parallel", "codegen-jobs=2", "codegen-partition-instructions=1"]
                        + (enabled ? ["report-native-partition-plan"] : [])
                    let ctx = CompilationContext(
                        options: CompilerOptions(
                            moduleName: "PlanReceiptLibrary", inputs: [source], outputPath: output,
                            emit: .library, target: .hostDefault(), optLevel: opt,
                            frontendFlags: flags, includeStdlib: false, allowDefaultStdlibLibrary: false
                        ),
                        sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
                    )
                    try runToLowering(ctx)
                    try CodegenPhase().run(ctx)
                    let root = URL(fileURLWithPath: output + ".kklib")
                    let all = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]))
                    var files: [String: Data] = [:]
                    for case let file as URL in all {
                        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
                        files[String(file.path.dropFirst(root.path.count + 1))] = try Data(contentsOf: file)
                    }
                    #expect(files.keys.filter { $0.hasPrefix("objects/") }.count > 3)
                    #expect(files.keys.filter { $0.hasPrefix("inline-kir/") }.count == 2)
                    trees.append(files)
                }
                #expect(trees[0] == trees[1])
            }
        }
    }
}
#endif
