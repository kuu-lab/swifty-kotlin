import Testing
@testable import CompilerCore

@Suite("Boxing decision planner")
struct BoxingDecisionPlannerTests {
    private func decide(
        _ category: Int, _ sourcePrimitive: Int,
        targetNonNullPrimitive: Bool = false, targetPrimitive: Int = 15,
        targetNullablePrimitive: Bool = false, stringStruct: Bool = false
    ) -> (unbox: Bool, boxForCopy: Bool) {
        LeanBoxingDecisionPlanner.decisions(
            sourceCategory: category, sourcePrimitive: sourcePrimitive,
            targetIsPrimitiveNonNull: targetNonNullPrimitive, targetPrimitive: targetPrimitive,
            targetIsPrimitiveNullable: targetNullablePrimitive, targetIsNonNullStringStruct: stringStruct
        )
    }

    @Test("Authoritative decisions match the fallback across the finite case space")
    func parityWithFallback() throws {
        let transport = try #require(LeanParser.wordTransport)
        var checked = 0
        for category in 0...5 {
            for sourcePrimitive in [2, 3, 4, 5, 15] {
                for targetNonNull in [false, true] {
                    for targetNullable in [false, true] {
                        for targetPrimitive in [2, 4, 15] {
                            for stringStruct in [false, true] {
                                let lean = decide(
                                    category, sourcePrimitive,
                                    targetNonNullPrimitive: targetNonNull, targetPrimitive: targetPrimitive,
                                    targetNullablePrimitive: targetNullable, stringStruct: stringStruct
                                )
                                let legacy = LeanBoxingDecisionPlanner.fallback(
                                    sourceCategory: category, sourcePrimitive: sourcePrimitive,
                                    targetIsPrimitiveNonNull: targetNonNull, targetPrimitive: targetPrimitive,
                                    targetIsPrimitiveNullable: targetNullable, targetIsNonNullStringStruct: stringStruct
                                )
                                let result = try transport.call(BoxingDecisionInput(
                                    sourceCategory: UInt64(category), sourcePrimitive: UInt64(sourcePrimitive),
                                    targetIsPrimitiveNonNull: targetNonNull, targetPrimitive: UInt64(targetPrimitive),
                                    targetIsPrimitiveNullable: targetNullable, targetIsNonNullStringStruct: stringStruct
                                ))
                                #expect((result.unbox, result.boxForCopy) == legacy)
                                #expect(lean == legacy, "cat \(category) sp \(sourcePrimitive) tnp \(targetNonNull) tp \(targetPrimitive) tnpl \(targetNullable) ss \(stringStruct)")
                                checked += 1
                            }
                        }
                    }
                }
            }
        }
        #expect(checked == 720)
    }

    @Test func batchMatchesIndividualDecisions() throws {
        let transport = try #require(LeanParser.wordTransport)
        let rows = [2, 4, 15].map { primitive in
            BoxingDecisionInput(sourceCategory: 4, sourcePrimitive: UInt64(primitive),
                                targetIsPrimitiveNonNull: true, targetPrimitive: UInt64(primitive),
                                targetIsPrimitiveNullable: false, targetIsNonNullStringStruct: false)
        }
        let expected = try rows.map { try transport.call($0) }
        #expect(try transport.call(rows) == expected)
        #expect(try transport.call([BoxingDecisionInput]()).isEmpty)
    }

    @Test("Sentinel exceptions: double/float skip non-null unboxing; int/long do not")
    func sentinelExceptions() {
        #expect(!decide(4, 5, targetNonNullPrimitive: true, targetPrimitive: 5).unbox)
        #expect(!decide(4, 4, targetNonNullPrimitive: true, targetPrimitive: 4).unbox)
        #expect(decide(4, 2, targetNonNullPrimitive: true, targetPrimitive: 2).unbox)
        #expect(decide(4, 3, targetNonNullPrimitive: true, targetPrimitive: 3).unbox)
    }

    @Test("Any unboxes to primitives and the String aggregate but not references")
    func anyExceptions() {
        #expect(decide(0, 15, targetNonNullPrimitive: true, targetPrimitive: 2).unbox)
        #expect(decide(0, 15, stringStruct: true).unbox)
        #expect(!decide(0, 15).unbox)
    }

    @Test("Boxing for copy fires only for non-null primitive into same nullable primitive")
    func boxingForCopyCases() {
        #expect(decide(4, 2, targetPrimitive: 2, targetNullablePrimitive: true).boxForCopy)
        #expect(!decide(3, 2, targetPrimitive: 2, targetNullablePrimitive: true).boxForCopy)
        #expect(!decide(4, 2, targetPrimitive: 3, targetNullablePrimitive: true).boxForCopy)
    }
}

private extension LeanBoxingDecisionPlanner {
    static func fallback(
        sourceCategory: Int,
        sourcePrimitive: Int,
        targetIsPrimitiveNonNull: Bool,
        targetPrimitive: Int,
        targetIsPrimitiveNullable: Bool,
        targetIsNonNullStringStruct: Bool
    ) -> (unbox: Bool, boxForCopy: Bool) {
        let unbox: Bool
        switch sourceCategory {
        case catAnyOrNullableAny:
            unbox = targetIsPrimitiveNonNull || targetIsNonNullStringStruct
        case catNonValueClassReference, catTypeParam:
            unbox = targetIsPrimitiveNonNull
        case catPrimitiveNullable:
            unbox = targetIsPrimitiveNonNull && targetPrimitive == sourcePrimitive
        case catPrimitiveNonNull:
            unbox = targetIsPrimitiveNonNull && targetPrimitive == sourcePrimitive
                && sourcePrimitive != 4 && sourcePrimitive != 5
        default:
            unbox = false
        }
        let boxForCopy = sourceCategory == catPrimitiveNonNull
            && targetIsPrimitiveNullable && targetPrimitive == sourcePrimitive
        return (unbox, boxForCopy)
    }
}
