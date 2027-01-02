#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

struct JVMSerializationGenerationLifecycleTests {
    @Test func builtinContributorEmitsClassEnumAndNestedMetadataExactlyOnce() throws {
        // This test directly exercises the recursive JVM builder rather than
        // only using JVMFrontendPhase, which runs on the same large-stack worker.
        try LargeStackExecutor.run { try Self.verifyLifecycle() }
    }

    private static func verifyLifecycle() throws {
        let inputs = [
            "/SerializationStub.kt": """
            package kotlinx.serialization
            interface KSerializer<T>
            annotation class Serializable
            """,
            "/EnumFactory.kt": """
            package kotlinx.serialization.internal
            import kotlinx.serialization.KSerializer
            fun <T : Enum<T>> createSimpleEnumSerializer(serialName: String, values: Array<T>): KSerializer<T> = TODO()
            """,
            "/Records.kt": """
            package fixture
            import kotlinx.serialization.Serializable
            @Serializable class Record(val count: Int = 7, val name: String? = null)
            class Outer { @Serializable class Nested(val label: String) }
            @Serializable enum class Color { RED, GREEN }
            @Serializable class Unsupported<T>(val item: T)
            """,
        ]
        let options = CompilerOptions(moduleName: "SerializationFixture", inputs: inputs.keys.sorted(),
            outputPath: "/unused", emit: .jvmClass, target: .hostDefault(), includeStdlib: false)
        let frontend = CompilerDriver().runFrontend(options: options,
            inMemorySources: inputs.mapValues { Data($0.utf8) })
        try #require(!frontend.diagnostics.contains(where: { $0.severity == .error }))
        let builder = try JVMProgramBuilder(context: frontend.context)
        let program = try builder.build()
        let expectedClasses = ["fixture/Record$$serializer", "fixture/Outer$Nested$$serializer"]
        #expect(program.classes.filter { $0.name.hasSuffix("$$serializer") }.map(\.name).sorted() == expectedClasses.sorted())
        let classIndex = JVMClassFile.ClassIndex(program)
        var memberCount = 0
        for plan in builder.classes.values {
            let extra = try builder.generatedDeclarations.additionalClasses(for: plan)
            for generated in extra {
                let existing = try #require(program.classes.first(where: { $0.name == generated.name }))
                let oldBytes = try JVMClassFile.emit(existing, program: program, classIndex: classIndex)
                let newBytes = try JVMClassFile.emit(generated, program: program, classIndex: classIndex)
                #expect(oldBytes == newBytes)
            }
            let names = builder.generatedDeclarations.nestedNames(for: plan)
            let members = try builder.generatedDeclarations.members(for: plan)
                + builder.generatedDeclarations.enumMembers(for: plan)
            guard !names.isEmpty || !members.isEmpty else { continue }
            let existing = try #require(program.classes.first(where: { $0.name == plan.name }))
            if !names.isEmpty {
                #expect(names == ["$serializer"])
                #expect(existing.nestedNames.filter { $0 == "$serializer" }.count == 1)
                #expect(existing.nestedNames.last == "$serializer")
            }
            var replacement = existing
            for member in members {
                let indices = replacement.functions.indices.filter {
                    replacement.functions[$0].reference.name == member.reference.name
                        && replacement.functions[$0].reference.descriptor == member.reference.descriptor
                }
                #expect(indices.count == 1)
                replacement.functions[try #require(indices.first)] = member
                memberCount += 1
            }
            let oldBytes = try JVMClassFile.emit(existing, program: program, classIndex: classIndex)
            let newBytes = try JVMClassFile.emit(replacement, program: program, classIndex: classIndex)
            #expect(oldBytes == newBytes)
        }
        #expect(memberCount == 5)
        let message = builder.generatedDeclarations.unsupportedLocalDiagnostic(named: frontend.context.interner.intern("Unsupported"))
        #expect(message?.hasPrefix("The JVM backend does not generate a serializer for @Serializable class Unsupported;") == true)
        #expect(builder.generatedDeclarations.unsupportedLocalDiagnostic(named: frontend.context.interner.intern("Record")) == nil)

        // An ordinary module has no generation authority despite the built-in
        // serialization plugin being registered for Sema.
        let plainOptions = CompilerOptions(moduleName: "Plain", inputs: ["/Plain.kt"], outputPath: "/unused",
            emit: .jvmClass, target: .hostDefault(), includeStdlib: false)
        let plain = CompilerDriver().runFrontend(options: plainOptions,
            inMemorySources: ["/Plain.kt": Data("class Plain".utf8)])
        try #require(!plain.diagnostics.contains(where: { $0.severity == .error }))
        let plainBuilder = try JVMProgramBuilder(context: plain.context)
        #expect(KotlinxSerializationPlugin().jvmGeneratedDeclarations(in: plainBuilder) == nil)
    }
}
#endif
