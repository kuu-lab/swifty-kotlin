#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func valueClassGeneratedSemanticsMatchCarrierPoliciesInBuilderIR() throws {
        let path = "/virtual/ValueSemanticsIR.kt"
        let source = """
        @JvmInline value class FloatValue(val value: Float)
        @JvmInline value class IntsValue(val value: IntArray)
        @JvmInline value class StringsValue(val value: Array<String>)
        @JvmInline value class OverridesValue(val value: Int) {
            override fun equals(other: Any?): Boolean = true
            override fun hashCode(): Int = 17
            override fun toString(): String = "custom"
        }
        """
        let options = CompilerOptions(
            moduleName: "ValueSemanticsIR",
            inputs: [path],
            outputPath: "/virtual/ValueSemanticsIR.jar",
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

        func valueClass(_ name: String) throws -> JVMClass {
            try #require(program.classes.first { $0.name == name })
        }
        func methods(_ owner: JVMClass) -> [JVMFunction] {
            owner.functions.filter { ["equals", "hashCode", "toString"].contains($0.reference.name) }
        }
        func calls(_ function: JVMFunction) -> [String] {
            function.instructions.compactMap { instruction in
                guard case let .foreignCall(method, _, _, _) = instruction else { return nil }
                return "\(method.owner).\(method.name)\(method.descriptor)"
            }
        }

        let floatValue = try valueClass("FloatValue")
        let floatMethods = methods(floatValue)
        #expect(floatMethods.map(\.reference.name) == ["equals", "hashCode", "toString"])
        #expect(calls(try #require(floatMethods.first { $0.reference.name == "equals" }))
            .contains("java/lang/Float.compare(FF)I"))
        #expect(calls(try #require(floatMethods.first { $0.reference.name == "toString" }))
            .contains("java/lang/StringBuilder.append(F)Ljava/lang/StringBuilder;"))

        let intsValue = try valueClass("IntsValue")
        let intsHash = try #require(methods(intsValue).first { $0.reference.name == "hashCode" })
        let intsString = try #require(methods(intsValue).first { $0.reference.name == "toString" })
        #expect(calls(intsHash).contains("java/util/Arrays.hashCode([I)I"))
        #expect(calls(intsString).contains("java/util/Arrays.toString([I)Ljava/lang/String;"))

        let stringsValue = try valueClass("StringsValue")
        let stringsHash = try #require(methods(stringsValue).first { $0.reference.name == "hashCode" })
        let stringsString = try #require(methods(stringsValue).first { $0.reference.name == "toString" })
        #expect(calls(stringsHash).contains("java/util/Arrays.hashCode([Ljava/lang/Object;)I"))
        #expect(calls(stringsString).contains("java/util/Arrays.toString([Ljava/lang/Object;)Ljava/lang/String;"))

        let overridesValue = try valueClass("OverridesValue")
        let overridesMethods = methods(overridesValue)
        #expect(overridesMethods.map(\.reference.name) == ["equals", "hashCode", "toString"])
        let overridesEquals = try #require(overridesMethods.first { $0.reference.name == "equals" })
        #expect(!overridesEquals.instructions.contains { if case .instanceOf = $0 { return true }; return false })
        #expect(overridesEquals.instructions.contains {
            if case let .constant(.boolean(value), _) = $0 { return value }
            return false
        })
        let overridesHash = try #require(overridesMethods.first { $0.reference.name == "hashCode" })
        #expect(!calls(overridesHash).contains { $0.hasPrefix("java/lang/Integer.hashCode") })
        #expect(overridesHash.instructions.contains {
            if case let .constant(.int(value), _) = $0 { return value == 17 }
            return false
        })
        let overridesString = try #require(overridesMethods.first { $0.reference.name == "toString" })
        #expect(!calls(overridesString).contains { $0.hasPrefix("java/lang/StringBuilder.append") })
        #expect(overridesString.instructions.contains {
            if case let .constant(.string(value), _) = $0 { return value == "custom" }
            return false
        })
    }
}
#endif
