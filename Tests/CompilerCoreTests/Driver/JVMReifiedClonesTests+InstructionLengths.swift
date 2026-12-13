@testable import CompilerCore
import Testing

extension JVMReifiedClonesTests {
    @Test(arguments: [(8, 3), (9, 2), (10, 1), (11, 0)])
    func switchLengthsAcrossAlignedHeaderWindows(_ pc: Int, _ padding: Int) {
        let tableHeader: [UInt8] = [0, 0, 0, 0, 0xff, 0xff, 0xff, 0xfe, 0, 0, 0, 1]
        let lookupHeader: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 2]
        let cases: [(UInt8, [UInt8], Int, Int)] = [
            (0xaa, tableHeader, 16, 29),
            (0xab, lookupHeader, 16, 25),
        ]
        for (opcode, header, payload, unpaddedLength) in cases {
            let prefix = Array(repeating: UInt8(0), count: pc) + [opcode]
                + Array(repeating: UInt8(0), count: padding)
            let code = prefix + header + Array(repeating: UInt8(0), count: payload)
            #expect(JVMBytecode.length(of: code, at: pc) == unpaddedLength + padding)
            #expect(JVMBytecode.length(of: Array(code.dropLast()), at: pc) == nil)
            #expect(JVMBytecode.length(of: prefix + header.dropLast(), at: pc) == nil)
        }
    }
}
