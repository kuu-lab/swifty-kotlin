@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMMethodParametersTests {
    @Test
    func emitsOneParameterNamePerConstructorDescriptorEntry() throws {
        let path = "/virtual/Meter.kt"
        let source = """
        class Meter(val offset: Long, val ratio: Double) {
            constructor(offset: Long) : this(offset, 0.0)
        }
        """
        let options = CompilerOptions(
            moduleName: "ConstructorParametersTest",
            inputs: [path],
            outputPath: "/virtual/classes",
            emit: .jvmClass,
            target: .hostDefault(),
            javaParameters: true
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)
        let meter = try #require(program.classes.first { $0.name == "Meter" })
        for (descriptor, names) in [("(JD)V", ["offset", "ratio"]), ("(J)V", ["offset"])] {
            let function = try #require(meter.functions.first {
                $0.isConstructor && $0.reference.descriptor == descriptor
            })
            #expect(function.javaParameters.map(\.name) == names)
        }

        let index = JVMClassFile.ClassIndex(program)
        let name = Array("MethodParameters".utf8)
        let attributeNameEntry = Data([1, 0, UInt8(name.count)] + name)
        let named = try JVMClassFile.emit(meter, program: program, javaParameters: true, classIndex: index)
        let unnamed = try JVMClassFile.emit(meter, program: program, classIndex: index)
        #expect(named.range(of: attributeNameEntry) != nil)
        #expect(unnamed.range(of: attributeNameEntry) == nil)
    }
}
