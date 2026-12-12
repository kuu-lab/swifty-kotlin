#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite("JVM String format Lean migration")
struct JVMStringFormatLeanMigrationTests {
    private func names(_ interner: StringInterner) -> KnownCompilerNames {
        KnownCompilerNames(interner: interner)
    }

    private func exactParent(_ names: KnownCompilerNames) -> [InternedString] {
        [names.kotlin, names.string, names.companion]
    }

    @Test("Exact companion format plans receiver, arguments, and immediate spread snapshots in order")
    func exactCompanionPlanOrdersEvaluation() {
        let interner = StringInterner()
        let knownNames = names(interner)
        let decision = LeanJVMStringFormatPlan.decision(
            symbolName: knownNames.format,
            parentFQName: exactParent(knownNames),
            argumentCount: 4,
            hasReceiver: true,
            spreadFlags: [true, false, true],
            knownNames: knownNames
        )
        #expect(decision == .applicable([
            .evaluateReceiver,
            .evaluateFormat,
            .evaluateSpread(0), .snapshotSpread(0),
            .evaluateValue(1),
            .evaluateSpread(2), .snapshotSpread(2),
            .packObjectArray,
            .callJDKFormat
        ]))
    }

    @Test("Receiverless plan starts with the format argument and normal varargs have no snapshots")
    func receiverlessNormalArguments() {
        let interner = StringInterner()
        let knownNames = names(interner)
        let decision = LeanJVMStringFormatPlan.decision(
            symbolName: knownNames.format,
            parentFQName: exactParent(knownNames),
            argumentCount: 3,
            hasReceiver: false,
            spreadFlags: [false, false],
            knownNames: knownNames
        )
        #expect(decision == .applicable([
            .evaluateFormat,
            .evaluateValue(0),
            .evaluateValue(1),
            .packObjectArray,
            .callJDKFormat
        ]))
    }

    @Test("Same-named user declarations outside the exact stdlib companion are preserved")
    func sameNameUserDeclarationsAreNotApplicable() {
        let interner = StringInterner()
        let knownNames = names(interner)
        let userCompanion = [interner.intern("Box"), interner.intern("Companion")]
        let prefixWithExtraSegment = exactParent(knownNames) + [interner.intern("Nested")]
        for parent in [userCompanion, prefixWithExtraSegment, []] {
            let decision = LeanJVMStringFormatPlan.decision(
                symbolName: knownNames.format,
                parentFQName: parent,
                argumentCount: 2,
                hasReceiver: true,
                spreadFlags: [false],
                knownNames: knownNames
            )
            #expect(decision == .notApplicable, "\(parent.map { $0.rawValue })")
        }
    }

    @Test("Other member names and missing format arguments are not applicable")
    func nameAndArityGate() {
        let interner = StringInterner()
        let knownNames = names(interner)
        let wrongName = LeanJVMStringFormatPlan.decision(
            symbolName: interner.intern("userFormat"),
            parentFQName: exactParent(knownNames),
            argumentCount: 2,
            hasReceiver: false,
            spreadFlags: [false],
            knownNames: knownNames
        )
        let missingFormat = LeanJVMStringFormatPlan.decision(
            symbolName: knownNames.format,
            parentFQName: exactParent(knownNames),
            argumentCount: 0,
            hasReceiver: false,
            spreadFlags: [],
            knownNames: knownNames
        )
        #expect(wrongName == .notApplicable)
        #expect(missingFormat == .notApplicable)
    }

    @Test("Typed bridge reports malformed transport instead of a partial plan")
    func malformedTransportIsRejected() {
        let interner = StringInterner()
        let knownNames = names(interner)
        func word(_ id: InternedString) -> UInt64 {
            UInt64(UInt32(bitPattern: id.rawValue))
        }
        let result = LeanParser.jvmStringFormat(JVMStringFormatInput(
            spreadFlags: [2],
            symbolName: word(knownNames.format),
            formatName: word(knownNames.format),
            parentSegmentCount: 3,
            parentFirst: word(knownNames.kotlin),
            parentSecond: word(knownNames.string),
            parentThird: word(knownNames.companion),
            kotlinName: word(knownNames.kotlin),
            stringName: word(knownNames.string),
            companionName: word(knownNames.companion),
            argumentCount: 2,
            hasReceiver: 0
        ))
        #expect(result?.words == [2])
    }
}
#endif
