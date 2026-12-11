import Testing
@testable import CompilerCore

@Suite("JVM annotation argument mapping Lean migration")
struct JVMAnnotationArgumentMappingLeanMigrationTests {
    private typealias Fact = JVMAnnotationArgumentMappingFact
    private typealias Row = JVMAnnotationArgumentMappingRow
    private typealias Plan = JVMAnnotationArgumentMappingPlan

    private func fact(_ bound: Int?, spread: Bool = false) -> Fact {
        Fact(boundParameterIndex: bound, isSpread: spread)
    }

    /// Test-only compatibility oracle for the pre-migration guard. Evaluation
    /// is intentionally absent because mapping validation is pure; the scan
    /// stops before the first invalid argument expression would be evaluated.
    private func legacy(parameterSymbolPresent: [Bool], arguments: [Fact]) -> Plan {
        var supplied: Set<Int> = []
        var rows: [Row] = []
        for (index, argument) in arguments.enumerated() {
            let parameter = argument.boundParameterIndex ?? index
            func invalid(_ reason: JVMAnnotationArgumentMappingInvalidReason) -> Plan {
                rows.append(.invalid(parameter: parameter, reason: reason))
                return Plan(complete: false, rows: rows)
            }
            if argument.isSpread { return invalid(.spread) }
            if !parameterSymbolPresent.indices.contains(parameter) { return invalid(.outOfRange) }
            if !supplied.insert(parameter).inserted { return invalid(.duplicate) }
            if !parameterSymbolPresent[parameter] { return invalid(.missingSymbol) }
            rows.append(.valid(parameter))
        }
        return Plan(complete: true, rows: rows)
    }

    private func expectParity(
        parameterSymbolPresent: [Bool],
        arguments: [Fact]
    ) throws {
        let actual = try #require(
            LeanParser.jvmAnnotationArgumentMapping(
                parameterSymbolPresent: parameterSymbolPresent,
                arguments: arguments
            ),
            "Lean annotation argument mapping entry is unavailable"
        )
        #expect(actual == legacy(parameterSymbolPresent: parameterSymbolPresent, arguments: arguments))
    }

    @Test("Generated entry accepts a valid row and rejects malformed shapes")
    func generatedEntryPointShapeValidation() throws {
        let valid = try #require(LeanParser.runScan(JVMAnnotationArgumentMappingInput(
            words: [1, 0, 0, 0],
            argumentCount: 1,
            valueParameterCount: 1
        )))
        #expect(valid.words == [1, 1, 1, 0, 0])

        for malformed in [
            JVMAnnotationArgumentMappingInput(words: [1, 0], argumentCount: 1, valueParameterCount: 1),
            JVMAnnotationArgumentMappingInput(words: [2, 0, 0, 0], argumentCount: 1, valueParameterCount: 1),
            JVMAnnotationArgumentMappingInput(words: [1, 2, 0, 0], argumentCount: 1, valueParameterCount: 1),
        ] {
            let result = try #require(LeanParser.runScan(malformed))
            #expect(result.words.isEmpty)
        }
    }

    @Test("Binding fallback and explicit targets stay in source argument order")
    func bindingFallbackAndSourceOrder() throws {
        try expectParity(
            parameterSymbolPresent: [true, true, true],
            arguments: [fact(nil), fact(nil), fact(nil)]
        )
        let reordered = try #require(LeanParser.jvmAnnotationArgumentMapping(
            parameterSymbolPresent: [true, true, true],
            arguments: [fact(2), fact(0), fact(1)]
        ))
        #expect(reordered.complete)
        #expect(reordered.rows == [.valid(2), .valid(0), .valid(1)])

        let fallbackAfterNamed = try #require(LeanParser.jvmAnnotationArgumentMapping(
            parameterSymbolPresent: [true, true, true],
            arguments: [fact(2), fact(nil)]
        ))
        #expect(fallbackAfterNamed.rows == [.valid(2), .valid(1)])
    }

    @Test("Validation precedence and first-invalid truncation match the legacy guard")
    func validationPrecedenceAndFirstInvalidOrder() throws {
        try expectParity(parameterSymbolPresent: [true], arguments: [fact(0, spread: true)])
        try expectParity(parameterSymbolPresent: [true], arguments: [fact(1, spread: true)])
        try expectParity(parameterSymbolPresent: [true], arguments: [fact(1)])
        try expectParity(parameterSymbolPresent: [true], arguments: [fact(0), fact(0)])
        try expectParity(parameterSymbolPresent: [true, false], arguments: [fact(1)])
        try expectParity(parameterSymbolPresent: [true], arguments: [fact(nil), fact(nil)])

        let duplicate = try #require(LeanParser.jvmAnnotationArgumentMapping(
            parameterSymbolPresent: [true, true],
            arguments: [fact(nil), fact(0), fact(1)]
        ))
        #expect(!duplicate.complete)
        #expect(duplicate.rows == [
            .valid(0),
            .invalid(parameter: 0, reason: .duplicate),
        ])

        let invalidFinal = try #require(LeanParser.jvmAnnotationArgumentMapping(
            parameterSymbolPresent: [true],
            arguments: [fact(0), fact(0, spread: true)]
        ))
        #expect(!invalidFinal.complete)
        #expect(invalidFinal.rows.count == 2)
        #expect(invalidFinal.rows.last == .invalid(parameter: 0, reason: .spread))
    }

    @Test("Small fact matrix matches the compatibility oracle")
    func boundedMatrixParity() throws {
        for parameterCount in 0 ... 2 {
            let presenceMaskCount = 1 << parameterCount
            for presenceMask in 0 ..< presenceMaskCount {
                let present = (0 ..< parameterCount).map { (presenceMask & (1 << $0)) != 0 }
                for argumentCount in 0 ... 2 {
                    for mode in 0 ... 3 {
                        for spreadMask in 0 ... 3 {
                            let arguments = (0 ..< argumentCount).map { index in
                                let hasBinding = (mode & (1 << index)) != 0
                                let bound = (mode + index) % (parameterCount + 2)
                                return fact(hasBinding ? bound : nil, spread: (spreadMask & (1 << index)) != 0)
                            }
                            try expectParity(parameterSymbolPresent: present, arguments: arguments)
                        }
                    }
                }
            }
        }
    }
}
