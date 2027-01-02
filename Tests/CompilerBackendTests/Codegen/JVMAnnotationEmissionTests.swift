#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func annotationConstructorsPreserveArgumentMappingInBuilderIR() throws {
        let path = "/virtual/JVMAnnotationArgumentMappingIR.kt"
        let source = """
        annotation class Choice(val first: Int = 1, val second: Int = 2, val third: Int = 3)

        fun firstValue(): Int = 11
        fun secondValue(): Int = 22
        fun thirdValue(): Int = 33

        fun reorderedSite(): Choice = Choice(third = thirdValue(), first = firstValue(), second = secondValue())
        fun defaultSite(): Choice = Choice(second = secondValue())
        """
        let options = CompilerOptions(
            moduleName: "JVMAnnotationArgumentMappingIR",
            inputs: [path],
            outputPath: "/virtual/JVMAnnotationArgumentMappingIR.jar",
            emit: .jvmJar,
            target: .hostDefault(),
            includeStdlib: false
        )
        let frontend = CompilerDriver().runFrontend(
            options: options,
            inMemorySources: [path: Data(source.utf8)]
        )
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
        let program = try #require(frontend.context.jvmProgram)

        func function(_ name: String) throws -> JVMFunction {
            try #require(program.functions.first { $0.reference.name == name }, "Missing JVM IR function \(name)")
        }
        func namedConstants(in function: JVMFunction) -> [String] {
            function.instructions.compactMap { instruction in
                guard case let .constant(.string(value), _) = instruction else { return nil }
                return value
            }
        }
        func calls(in function: JVMFunction) -> [String] {
            function.instructions.compactMap { instruction in
                switch instruction {
                case let .call(reference, _, _): reference.name
                case let .foreignCall(method, _, _, _): method.name
                default: nil
                }
            }
        }
        func mapPutCountBeforeCallBy(in function: JVMFunction) -> Int {
            var count = 0
            for instruction in function.instructions {
                if case let .foreignCall(method, _, _, _) = instruction {
                    if method.name == "callBy" { return count }
                    if method.owner == "java/util/Map", method.name == "put" { count += 1 }
                }
            }
            return -1
        }

        let reordered = try function("reorderedSite")
        #expect(namedConstants(in: reordered) == ["third", "first", "second"])
        #expect(calls(in: reordered).filter { ["thirdValue", "firstValue", "secondValue"].contains($0) }
            == ["thirdValue", "firstValue", "secondValue"])
        #expect(mapPutCountBeforeCallBy(in: reordered) == 4)

        let defaulted = try function("defaultSite")
        #expect(namedConstants(in: defaulted) == ["second"])
        #expect(calls(in: defaulted).contains("callBy"))
        #expect(mapPutCountBeforeCallBy(in: defaulted) == 2)
    }
}
#endif
