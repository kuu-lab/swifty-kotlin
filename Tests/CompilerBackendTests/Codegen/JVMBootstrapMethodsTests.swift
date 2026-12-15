@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct JVMBootstrapMethodsTests {
    @Test
    func encodesMixedArityMethodsInClassfileOrder() throws {
        let bytes = try LeanJVMBootstrapMethods.encode([
            JVMBootstrapMethod(methodHandle: 0x1234, arguments: []),
            JVMBootstrapMethod(methodHandle: 0xFFFF, arguments: [0xABCD, 1]),
        ])
        #expect(bytes == [0, 2, 0x12, 0x34, 0, 0, 0xFF, 0xFF, 0, 2, 0xAB, 0xCD, 0, 1])
    }

    @Test
    func preservesFullWidthCountsAndRejectsOverflow() throws {
        let method = JVMBootstrapMethod(methodHandle: 1, arguments: [])
        let methods = Array(repeating: method, count: 65535)
        let table = try LeanJVMBootstrapMethods.encode(methods)
        #expect(table.count == 262142)
        #expect(Array(table.prefix(2)) == [255, 255])
        #expect(throws: LeanJVMBootstrapMethods.Failure.tooManyMethods) {
            try LeanJVMBootstrapMethods.encode(methods + [method])
        }
        let arguments = Array(repeating: UInt16(0x1234), count: 65535)
        let row = try LeanJVMBootstrapMethods.encode([.init(methodHandle: 1, arguments: arguments)])
        #expect(row.count == 131076)
        #expect(Array(row.prefix(8)) == [0, 1, 0, 1, 255, 255, 18, 52])
        #expect(throws: LeanJVMBootstrapMethods.Failure.tooManyArguments) {
            try LeanJVMBootstrapMethods.encode([.init(methodHandle: 1, arguments: arguments + [1])])
        }
    }

    @Test
    func poolOmitsEmptyAttributeAndReusesBootstrapForRepeatedSites() throws {
        let pool = JVMConstantPool()
        #expect(try pool.bootstrapMethodsAttribute() == nil)
        let reference = JVMFunctionReference(name: "impl", parameters: [], result: .unit, owner: "Example")
        for name in ["first", "second"] {
            _ = try pool.invokeDynamic(
                name: name, descriptor: "()Ljava/lang/Runnable;", samDescriptor: "()V",
                implementation: reference, instantiatedDescriptor: "()V"
            )
        }
        let attribute = try #require(try pool.bootstrapMethodsAttribute())
        #expect(try pool.utf8("BootstrapMethods") == attribute.nameIndex)
        #expect(Array(attribute.data) == [0, 1, 0, 7, 0, 3, 0, 15, 0, 14, 0, 15])
    }
}
