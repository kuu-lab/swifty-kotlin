@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct JVMBootstrapMethodsTests {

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
