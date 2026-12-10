#if canImport(Testing)
@testable import CompilerBackend
import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func branchPatchMatchesLegacyBytesAndFailures(wide: Bool) throws {
        let cases: [(opcodePC: Int, targetPC: Int?, codeSize: Int)] = [
            (8, 8, 16), (0, 6, 16), (8, 0, 16), (0, nil, 16),
            (0, 32_767, 65_535), (32_768, 0, 65_535),
            (0, 32_768, 65_535), (32_769, 0, 65_535),
            (0, 65_534, 65_535), (65_530, 0, 65_535), (0, nil, 65_536),
        ] + (wide ? [(0, 16, 16)] : [])

        for (opcodePC, targetPC, codeSize) in cases {
            var assembler = branchFixture(wide: wide, opcodePC: opcodePC, targetPC: targetPC, codeSize: codeSize)
            let legacy = Result { try legacyBranchPatch(assembler.code.data, wide: wide, opcodePC: opcodePC, targetPC: targetPC) }
            let migrated = Result { try assembler.finish() }
            let fixture = "opcode at \(opcodePC), target \(String(describing: targetPC)), code size \(codeSize)"
            switch (legacy, migrated) {
            case let (.success(expected), .success(actual)):
                #expect(actual == expected, "\(fixture)")
            case let (.failure(expected), .failure(actual)):
                #expect(String(describing: actual) == String(describing: expected), "\(fixture)")
            default:
                Issue.record("Legacy and Lean disagree on patch acceptance for \(fixture)")
            }
        }
    }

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

    private func legacyBranchPatch(_ code: Data, wide: Bool, opcodePC: Int, targetPC: Int?) throws -> Data {
        guard code.count <= 65_535 else { throw JVMEmissionError.limit("JVM method bytecode exceeds 65535 bytes.") }
        let operand: Data
        if wide {
            guard let targetPC, targetPC < code.count else { throw JVMEmissionError.limit("JVM branch target is missing or outside method code.") }
            operand = withUnsafeBytes(of: Int32(targetPC - opcodePC).bigEndian) { Data($0) }
        } else {
            guard let targetPC, let delta = Int16(exactly: targetPC - opcodePC) else { throw JVMEmissionError.limit("JVM inline default expression exceeds the branch limit.") }
            operand = withUnsafeBytes(of: delta.bigEndian) { Data($0) }
        }
        let start = opcodePC + 1
        var patched = code
        patched.replaceSubrange(start..<(start + operand.count), with: operand)
        return patched
    }
}
#endif
