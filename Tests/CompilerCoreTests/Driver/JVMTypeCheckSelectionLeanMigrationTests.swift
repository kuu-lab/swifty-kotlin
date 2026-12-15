@testable import CompilerCore
import Foundation
import Testing

@Suite("JVM type-check selection Lean migration")
struct JVMTypeCheckSelectionLeanMigrationTests {
    private func castInput(
        safe: Bool,
        semantic: Bool,
        runtimeToken: Bool,
        inlineReified: Bool,
        mutableCollection: LeanBindings.JVMTypeCheckSelection.MutableCollectionKind?,
        targetNullable: Bool,
        objectNullable: Bool,
        referenceSupported: Bool
    ) -> JVMCastSelectionInput {
        JVMCastSelectionInput(
            safe: safe,
            hasSemanticTarget: semantic,
            runtimeTokenAvailable: runtimeToken,
            inlineReifiedAvailable: inlineReified,
            mutableCollection: mutableCollection,
            targetNullable: targetNullable,
            objectNullable: objectNullable,
            referenceTargetSupported: referenceSupported
        )
    }

    private func instanceInput(
        runtimeToken: Bool,
        inlineReified: Bool,
        mutableCollection: LeanBindings.JVMTypeCheckSelection.MutableCollectionKind?,
        referenceKnown: Bool,
        referenceSupported: Bool,
        nullableTarget: Bool
    ) -> JVMInstanceCheckSelectionInput {
        JVMInstanceCheckSelectionInput(
            runtimeTokenAvailable: runtimeToken,
            inlineReifiedAvailable: inlineReified,
            mutableCollection: mutableCollection,
            referenceFactsKnown: referenceKnown,
            referenceTargetSupported: referenceSupported,
            nullableTarget: nullableTarget
        )
    }

    @Test("semantic-dependent cast routes stay gated when the cast target binding is absent")
    func semanticGateDominatesInconsistentFacts() {
        let row = castInput(
            safe: false,
            semantic: false,
            runtimeToken: true,
            inlineReified: true,
            mutableCollection: .mutableList,
            targetNullable: false,
            objectNullable: true,
            referenceSupported: true
        )
        let selected = LeanParser.jvmCastSelection(row)
        #expect(selected.route == .referenceUnsafeConvert)
        #expect(selected.inlineOperation == 0)
    }

    @Test("high-priority instance routes do not request reference facts")
    func highPriorityInstanceRoutesDoNotEraseFallbackType() {
        let runtime = LeanParser.jvmInstanceCheckSelection(instanceInput(
            runtimeToken: true,
            inlineReified: true,
            mutableCollection: .mutableList,
            referenceKnown: false,
            referenceSupported: false,
            nullableTarget: true
        ))
        #expect(runtime.route == .runtimeToken)
        #expect(!runtime.nullIsInstance)

        let inline = LeanParser.jvmInstanceCheckSelection(instanceInput(
            runtimeToken: false,
            inlineReified: true,
            mutableCollection: .mutableList,
            referenceKnown: false,
            referenceSupported: false,
            nullableTarget: true
        ))
        #expect(inline.route == .inlineReified)
        #expect(!inline.nullIsInstance)
    }

    @Test("unsupported instance reference wins before mutable collection intrinsics")
    func unsupportedReferencePrecedesMutableCollection() {
        let selected = LeanParser.jvmInstanceCheckSelection(instanceInput(
            runtimeToken: false,
            inlineReified: false,
            mutableCollection: .mutableList,
            referenceKnown: true,
            referenceSupported: false,
            nullableTarget: true
        ))
        #expect(selected.route == .unsupported)
        #expect(!selected.nullIsInstance)
    }

    @Test("inline reified cast opcode follows safe without changing route priority")
    func inlineReifiedOpcodeBoundary() {
        let unsafe = LeanParser.jvmCastSelection(castInput(
            safe: false,
            semantic: true,
            runtimeToken: false,
            inlineReified: true,
            mutableCollection: .mutableList,
            targetNullable: false,
            objectNullable: true,
            referenceSupported: true
        ))
        let safe = LeanParser.jvmCastSelection(castInput(
            safe: true,
            semantic: true,
            runtimeToken: false,
            inlineReified: true,
            mutableCollection: .mutableList,
            targetNullable: true,
            objectNullable: true,
            referenceSupported: false
        ))
        #expect(unsafe.route == .inlineReified)
        #expect(unsafe.inlineOperation == 1)
        #expect(safe.route == .inlineReified)
        #expect(safe.inlineOperation == 2)
    }

    @Test("JVM instruction emission preserves route shapes and evaluates each cast source once")
    func instructionEmissionPreservesRouteShapesAndSingleEvaluation() throws {
        let path = "/virtual/JVMTypeCheckSelection.kt"
        let source = """
        inline fun <reified T> unsafeReified(value: Any?): T = value as T
        inline fun <reified T> safeReified(value: Any?): T? = value as? T
        inline fun <reified T> instanceReified(value: Any?): Boolean = value is T

        fun source(): Any? = null

        fun main() {
            source() as String
            source() as? String
            source() is String
            source() as MutableList<String>
            source() as? MutableList<String>
        }
        """
        let options = CompilerOptions(
            moduleName: "JVMTypeCheckSelection",
            inputs: [path],
            outputPath: "/virtual/JVMTypeCheckSelection.jar",
            emit: .jvmJar,
            target: .hostDefault()
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)
        let main = try #require(program.functions.first { $0.reference.name == "main" })

        let sourceCalls = main.instructions.filter { instruction in
            guard case let .call(reference, _, _) = instruction else { return false }
            return reference.name == "source"
        }
        #expect(sourceCalls.count == 5)

        let instanceTargets = main.instructions.compactMap { instruction -> String? in
            guard case let .instanceOf(_, target, _) = instruction else { return nil }
            return target
        }
        #expect(instanceTargets.contains("java/lang/String"))
        #expect(main.instructions.contains {
            if case .throwValue = $0 { return true }
            return false
        })
        #expect(main.instructions.contains {
            guard case let .foreignCall(method, _, _, _) = $0 else { return false }
            return method.owner == "java/lang/NullPointerException" && method.name == "<init>"
        })

        let intrinsicNames = main.instructions.compactMap { instruction -> String? in
            guard case let .foreignCall(method, _, _, _) = instruction,
                  method.owner == "kotlin/jvm/internal/TypeIntrinsics" else { return nil }
            return method.name
        }
        #expect(intrinsicNames.contains("asMutableList"))
        #expect(intrinsicNames.contains("isMutableList"))

        let reifiedOpcodes = program.functions.flatMap(\.instructions).compactMap { instruction -> Int? in
            guard case let .reifiedOperation(opcode, _, _, _) = instruction else { return nil }
            return opcode
        }
        #expect(reifiedOpcodes.contains(1))
        #expect(reifiedOpcodes.contains(2))
        #expect(reifiedOpcodes.contains(3))
    }

}
