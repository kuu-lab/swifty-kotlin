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
        mutableCollection: LeanJVMTypeCheckSelectionMutableCollectionKind?,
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

    private func legacyCast(_ row: JVMCastSelectionInput) -> (route: UInt8, inlineOperation: UInt8) {
        let semantic = row.hasSemanticTarget
        let route: UInt8
        if semantic && row.runtimeTokenAvailable {
            route = 0
        } else if semantic && row.inlineReifiedAvailable {
            route = 1
        } else if semantic && row.mutableCollection != nil {
            if row.safe { route = 4 }
            else if row.targetNullable { route = 2 }
            else { route = 3 }
        } else if !row.safe {
            route = !row.targetNullable && row.objectNullable && semantic ? 5 : 6
        } else {
            route = row.referenceTargetSupported ? 7 : 8
        }
        return (route, route == 1 ? (row.safe ? 2 : 1) : 0)
    }

    private func instanceInput(
        runtimeToken: Bool,
        inlineReified: Bool,
        mutableCollection: LeanJVMTypeCheckSelectionMutableCollectionKind?,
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

    private func legacyInstance(_ row: JVMInstanceCheckSelectionInput) -> (route: UInt8, nullIsInstance: Bool) {
        if row.runtimeTokenAvailable { return (0, false) }
        if row.inlineReifiedAvailable { return (1, false) }
        if !row.referenceFactsKnown { return (2, false) }
        if !row.referenceTargetSupported { return (5, false) }
        let nullable = row.nullableTarget
        return row.mutableCollection != nil ? (3, nullable) : (4, nullable)
    }

    @Test("cast priority and nullability matrix matches the legacy decision")
    func castBoundaryMatrix() {
        for safe in [false, true] {
            for semantic in [false, true] {
                for runtimeToken in [false, true] {
                    for inlineReified in [false, true] {
                        let collections: [LeanJVMTypeCheckSelectionMutableCollectionKind?] =
                            [nil] + LeanJVMTypeCheckSelectionMutableCollectionKind.allCases.map(Optional.some)
                        for mutableCollection in collections {
                            for targetNullable in [false, true] {
                                for objectNullable in [false, true] {
                                    for referenceSupported in [false, true] {
                                        let row = castInput(
                                            safe: safe,
                                            semantic: semantic,
                                            runtimeToken: runtimeToken,
                                            inlineReified: inlineReified,
                                            mutableCollection: mutableCollection,
                                            targetNullable: targetNullable,
                                            objectNullable: objectNullable,
                                            referenceSupported: referenceSupported
                                        )
                                        let selected = LeanParser.jvmCastSelection(row)
                                        let expected = legacyCast(row)
                                        #expect(selected.route.rawValue == expected.route, "row: \(row)")
                                        #expect(selected.inlineOperation == expected.inlineOperation, "row: \(row)")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @Test("instance-check staging, priority, and nullability matrix matches the legacy decision")
    func instanceBoundaryMatrix() {
        for runtimeToken in [false, true] {
            for inlineReified in [false, true] {
                let collections: [LeanJVMTypeCheckSelectionMutableCollectionKind?] =
                    [nil] + LeanJVMTypeCheckSelectionMutableCollectionKind.allCases.map(Optional.some)
                for mutableCollection in collections {
                    for referenceKnown in [false, true] {
                        for referenceSupported in [false, true] {
                            for nullableTarget in [false, true] {
                                let row = instanceInput(
                                    runtimeToken: runtimeToken,
                                    inlineReified: inlineReified,
                                    mutableCollection: mutableCollection,
                                    referenceKnown: referenceKnown,
                                    referenceSupported: referenceSupported,
                                    nullableTarget: nullableTarget
                                )
                                let selected = LeanParser.jvmInstanceCheckSelection(row)
                                let expected = legacyInstance(row)
                                #expect(selected.route.rawValue == expected.route, "row: \(row)")
                                #expect(selected.nullIsInstance == expected.nullIsInstance, "row: \(row)")
                            }
                        }
                    }
                }
            }
        }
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
