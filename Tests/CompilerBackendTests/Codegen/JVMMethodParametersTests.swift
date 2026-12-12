@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct JVMMethodParametersTests {
    @Test
    func encodesNamesAndAccessFlagsInClassfileOrder() throws {
        let pool = JVMConstantPool()
        for index in 1 ... 256 {
            _ = try pool.utf8("existing\(index)")
        }
        let parameters = [
            JVMMethodParameter("ascii", access: 0x0010),
            JVMMethodParameter("引数😀．\u{0}", access: 0x1000),
            JVMMethodParameter("period.\u{301}", access: 0x8000),
            JVMMethodParameter("semi;colon"),
            JVMMethodParameter("left[bracket"),
            JVMMethodParameter("forward/slash"),
            JVMMethodParameter("", access: 0x9000),
            JVMMethodParameter("last", access: 0x8000),
        ]
        let payload = try #require(try JVMClassFile.methodParameters(parameters, pool: pool))
        #expect(Array(payload) == [
            8,
            0x01, 0x01, 0x00, 0x10,
            0x01, 0x02, 0x10, 0x00,
            0x00, 0x00, 0x80, 0x00,
            0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x90, 0x00,
            0x01, 0x03, 0x80, 0x00,
        ])
        #expect(try pool.utf8("ascii") == 0x0101)
        #expect(try pool.utf8("引数😀．\u{0}") == 0x0102)
        #expect(try pool.utf8("last") == 0x0103)
        #expect(try pool.utf8("after") == 0x0104)
    }

    @Test
    func omitsEmptyAttributeAndEnforcesU1CountBeforeInterning() throws {
        let pool = JVMConstantPool()
        #expect(try JVMClassFile.methodParameters([], pool: pool) == nil)

        let parameters = Array(repeating: JVMMethodParameter("parameter", access: 0x8000), count: 255)
        let payload = try #require(try JVMClassFile.methodParameters(parameters, pool: pool))
        #expect(Array(payload) == [0xFF] + Array(repeating: [0x00, 0x01, 0x80, 0x00], count: 255).flatMap { $0 })

        let overflowPool = JVMConstantPool()
        let overLimit = parameters + [JVMMethodParameter("overflow")]
        let error = #expect(throws: JVMEmissionError.self) {
            try JVMClassFile.methodParameters(overLimit, pool: overflowPool)
        }
        #expect(error?.description == "JVM MethodParameters count exceeds the classfile limit.")
        #expect(try overflowPool.utf8("after") == 1)
    }
}
