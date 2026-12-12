@testable import CompilerCore
import Foundation
import Testing

@Suite("JVM static member Lean migration")
struct JVMStaticMembersLeanMigrationTests {
    private func candidate(
        hasSymbol: Bool = true,
        modifierBits: UInt64 = 0,
        isSuspend: Bool = false,
        resultIsUnit: Bool = false,
        annotations: [String] = ["JvmStatic"]
    ) -> JVMStaticMemberBridgeCandidate {
        JVMStaticMemberBridgeCandidate(
            hasSymbol: hasSymbol,
            modifierBits: modifierBits,
            isSuspend: isSuspend,
            resultIsUnit: resultIsUnit,
            annotations: annotations
        )
    }

    private func policies(
        ownerIsInterface: Bool = false,
        candidates: [JVMStaticMemberBridgeCandidate]
    ) throws -> [JVMStaticMemberBridgePolicy] {
        try #require(LeanParser.jvmStaticMemberBridgePolicies(
            ownerIsInterface: ownerIsInterface,
            candidates: candidates
        ))
    }

    @Test("Annotation matching accepts only short and fully qualified names")
    func annotationNamesAreExact() throws {
        for accepted in ["JvmStatic", "kotlin.jvm.JvmStatic"] {
            let planned = try policies(candidates: [candidate(annotations: [accepted])])
            #expect(planned.map(\.generatesBridge) == [true], Comment(rawValue: accepted))
        }
        for rejected in ["kotlin.JvmStatic", "example.JvmStatic", "JvmStaticAlias", ""] {
            let planned = try policies(candidates: [candidate(annotations: [rejected])])
            #expect(planned.map(\.generatesBridge) == [false], Comment(rawValue: rejected))
        }

        let syntheticForms = try policies(candidates: [
            candidate(annotations: ["JvmStatic", "JvmSynthetic"]),
            candidate(annotations: ["JvmStatic", "kotlin.jvm.JvmSynthetic"]),
            candidate(annotations: ["JvmStatic", "kotlin.JvmSynthetic"]),
        ])
        #expect(syntheticForms.map(\.isJvmSynthetic) == [true, true, false])
        #expect(syntheticForms.map { $0.access & 0x1000 } == [0x1000, 0x1000, 0])
    }

    @Test("Class and interface access flags preserve visibility and final policy")
    func accessFlagsMatchOwnerShape() throws {
        let privateBit = UInt64(1 << 2)
        let protectedBit = UInt64(1 << 3)
        let classPolicies = try policies(candidates: [
            candidate(),
            candidate(modifierBits: privateBit),
            candidate(modifierBits: protectedBit),
            candidate(modifierBits: privateBit | protectedBit),
            candidate(annotations: ["JvmStatic", "JvmSynthetic"]),
        ])
        #expect(classPolicies.map(\.access) == [0x0019, 0x001A, 0x001C, 0x001A, 0x1019])
        #expect(classPolicies.allSatisfy { $0.access & 0x0008 != 0 && $0.access & 0x0010 != 0 })

        let interfacePolicies = try policies(ownerIsInterface: true, candidates: [
            candidate(),
            candidate(modifierBits: privateBit),
            candidate(modifierBits: protectedBit),
            candidate(annotations: ["JvmStatic", "JvmSynthetic"]),
        ])
        #expect(interfacePolicies.map(\.access) == [0x0009, 0x000A, 0x000C, 0x1009])
        #expect(interfacePolicies.allSatisfy { $0.access & 0x0008 != 0 && $0.access & 0x0010 == 0 })
    }

    @Test("Suspend and unit facts are echoed in declaration order")
    func outputOrderAndPassthroughFacts() throws {
        let planned = try policies(candidates: [
            candidate(isSuspend: true, resultIsUnit: false),
            candidate(isSuspend: false, resultIsUnit: true, annotations: ["kotlin.jvm.JvmStatic"]),
            candidate(hasSymbol: false, isSuspend: true, resultIsUnit: true),
        ])
        #expect(planned.map(\.generatesBridge) == [true, true, false])
        #expect(planned.map(\.isSuspend) == [true, false, true])
        #expect(planned.map(\.resultIsUnit) == [false, true, true])
        #expect(planned.allSatisfy {
            !$0.isSynthetic && $0.isMetadataHidden && !$0.checksParameters
        })
    }

    @Test("Production frontend applies Lean policies to owner bridges")
    func productionFrontendUsesLeanPolicies() throws {
        let path = "/virtual/JvmStaticMembers.kt"
        let source = """
        interface InterfaceHolder {
            companion object {
                @JvmStatic fun interfaceAnswer(): Int = 7
            }
        }

        class Holder {
            companion object {
                @JvmStatic fun first(): Unit {}
                @JvmStatic suspend fun second(x: Int): Int = x
                @JvmStatic @JvmSynthetic fun hidden(): Unit {}
                fun notStatic(): Int = 0
            }
        }
        """
        let options = CompilerOptions(
            moduleName: "JvmStaticMembers",
            inputs: [path],
            outputPath: "/virtual/JvmStaticMembers.jar",
            emit: .jvmJar,
            target: .hostDefault()
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)

        let holder = try #require(program.classes.first { $0.name == "Holder" })
        let bridges = holder.functions.filter { ["first", "second", "hidden"].contains($0.reference.name) }
        #expect(bridges.map(\.reference.name) == ["first", "second", "hidden"])
        #expect(bridges.map(\.access) == [0x0019, 0x0019, 0x1019])
        #expect(bridges.map(\.isSuspend) == [false, true, false])
        #expect(bridges.map { $0.reference.result == .unit } == [true, false, true])
        #expect(bridges.map(\.isJvmSynthetic) == [false, false, true])
        #expect(bridges.allSatisfy {
            !$0.isSynthetic && $0.isMetadataHidden && !$0.checksParameters
        })

        let interfaceHolder = try #require(program.classes.first { $0.name == "InterfaceHolder" })
        let interfaceBridge = try #require(interfaceHolder.functions.first { $0.reference.name == "interfaceAnswer" })
        #expect(interfaceBridge.access == 0x0009)
        #expect(interfaceBridge.isMetadataHidden)
    }
}
