import Testing
@testable import CompilerCore

@Suite("JVM annotation argument mapping Lean migration")
struct JVMAnnotationArgumentMappingLeanMigrationTests {
    private typealias Fact = JVMAnnotationArgumentMappingFact
    private func fact(_ bound: Int?, spread: Bool = false) -> Fact {
        Fact(boundParameterIndex: bound, isSpread: spread)
    }

    private func expectMapping(
        parameterSymbolPresent: [Bool],
        arguments: [Fact],
        rows: [JVMAnnotationArgumentMappingRow],
        complete: Bool = false
    ) throws {
        let actual = try #require(
            LeanParser.jvmAnnotationArgumentMapping(
                parameterSymbolPresent: parameterSymbolPresent,
                arguments: arguments
            ),
            "Lean annotation argument mapping entry is unavailable"
        )
        #expect(actual.rows == rows)
        #expect(actual.complete == complete)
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
        try expectMapping(
            parameterSymbolPresent: [true, true, true],
            arguments: [fact(nil), fact(nil), fact(nil)],
            rows: [.valid(0), .valid(1), .valid(2)],
            complete: true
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

    @Test("Validation follows precedence and stops at the first invalid argument")
    func validationPrecedenceAndFirstInvalidOrder() throws {
        try expectMapping(
            parameterSymbolPresent: [true], arguments: [fact(0, spread: true)],
            rows: [.invalid(parameter: 0, reason: .spread)]
        )
        try expectMapping(
            parameterSymbolPresent: [true], arguments: [fact(1, spread: true)],
            rows: [.invalid(parameter: 1, reason: .spread)]
        )
        try expectMapping(
            parameterSymbolPresent: [true], arguments: [fact(1)],
            rows: [.invalid(parameter: 1, reason: .outOfRange)]
        )
        try expectMapping(
            parameterSymbolPresent: [true], arguments: [fact(0), fact(0)],
            rows: [.valid(0), .invalid(parameter: 0, reason: .duplicate)]
        )
        try expectMapping(
            parameterSymbolPresent: [true, false], arguments: [fact(1)],
            rows: [.invalid(parameter: 1, reason: .missingSymbol)]
        )
        try expectMapping(
            parameterSymbolPresent: [true], arguments: [fact(nil), fact(nil)],
            rows: [.valid(0), .invalid(parameter: 1, reason: .outOfRange)]
        )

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
}
