#if canImport(Testing)
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test
    func inverseBranchEmitsComplementaryOpcodeOrRejectsWithoutWriting() throws {
        let inverses: [UInt8] = [
            0x9A, 0x99, 0x9C, 0x9B, 0x9E, 0x9D, 0xA0, 0x9F,
            0xA2, 0xA1, 0xA4, 0xA3, 0xA6, 0xA5,
        ]
        for opcode in UInt8.min...UInt8.max {
            var assembler = JVMAssembler()
            if (0x99...0xA6).contains(opcode) {
                try assembler.branch(opcode, to: 42)
                assembler.mark(42)
                assembler.code.u1(0xB1)
                let bytes = try assembler.finish()
                #expect(Array(bytes) == [inverses[Int(opcode) - 0x99], 0, 8, 0xC8, 0, 0, 0, 5, 0xB1])
            } else {
                do {
                    try assembler.branch(opcode, to: 42)
                    Issue.record("Unexpectedly accepted opcode \(opcode)")
                } catch {
                    #expect(String(describing: error) == "Unsupported JVM conditional opcode.")
                }
                #expect(assembler.code.data.isEmpty)
                #expect(assembler.frames.isEmpty)
            }
        }
    }
}
#endif
