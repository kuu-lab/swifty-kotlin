#if canImport(Testing)
@testable import CompilerBackend
import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func branchPatchRejectsShortTargetAtEndOfCode() {
        var assembler = branchFixture(wide: false, opcodePC: 0, targetPC: 3, codeSize: 3)
        do {
            _ = try assembler.finish()
            Issue.record("Expected a branch limit error for a target at the end of the code")
        } catch {
            #expect(String(describing: error) == "JVM inline default expression exceeds the branch limit.")
        }
    }

    @Test
    func branchPatchClassfileVerifiesAndRuns() throws {
        try withWorkspace { root in
            let result = try compile("""
            inline fun readDefault(n: Int = 2): Int = n
            fun main() {
                var i = 0
                var sum = 0
                while (i < 4) {
                    if (i != 2) sum += i
                    i++
                }
                println(sum + readDefault())
            }
            """, root: root, mode: .jvmClass)
            try #require(result.0 == 0, "\(result.1.map(\.message))")

            let classes = root.appendingPathComponent("classes").path
            let run = try java(["-cp", classes, "HelloKt"])
            #expect(run.exitCode == 0)
            #expect(run.stdout == "6\n")
            #expect(run.stderr.isEmpty)

            let disassembly = try javap(["-classpath", classes, "-c", "-p", "HelloKt"])
            try #require(disassembly.exitCode == 0)
            let branches = disassembly.stdout.split(separator: "\n").compactMap { line -> (Int, Substring, Int)? in
                let parts = line.split(whereSeparator: \.isWhitespace)
                guard parts.count == 3, parts[0].hasSuffix(":"),
                      let pc = Int(parts[0].dropLast()), let target = Int(parts[2]) else { return nil }
                return (pc, parts[1], target)
            }
            #expect(branches.contains { $0.1 == "goto_w" && $0.0 < $0.2 })
            #expect(branches.contains { $0.1 == "goto_w" && $0.0 > $0.2 })
            #expect(branches.contains { $0.1 == "ifeq" && $0.0 < $0.2 })
        }
    }

    private func branchFixture(wide: Bool, opcodePC: Int, targetPC: Int?, codeSize: Int) -> JVMAssembler {
        var assembler = JVMAssembler()
        assembler.code.data = Data(repeating: 0, count: opcodePC)
        if wide { assembler.jump(1) }
        else { assembler.shortBranch(0x99, to: 1) }
        assembler.code.data.count = codeSize
        assembler.labels[1] = targetPC
        return assembler
    }
}
#endif
