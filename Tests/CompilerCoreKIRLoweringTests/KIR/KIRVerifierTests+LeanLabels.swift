#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension KIRVerifierTests {
    @Test
    func leanLabelsMatchSwiftForForwardBranchesDuplicatesAndInlineMarkers() throws {
        let value = KIRExprID(rawValue: 0)
        let marker = KIRExternalLoopJump.marker(for: 9)
        let body: [KIRInstruction] = [
            .jump(9),
            .label(2),
            .jumpIfEqual(lhs: value, rhs: value, target: marker),
            .label(2),
            .beginNonLocalReturnScope(value: value, target: 100),
            .jumpIfNotNull(value: value, target: 20),
            .jump(marker),
            .label(9),
            .jump(0),
            .jump(Int32.max),
            .label(Int32.max),
        ]

        for inlineOnly in [false, true] {
            let expected = inlineOnly ? [2, 3, 5, 8] : [2, 3, 5, 6, 8]
            for limit in [0, 2, 20] {
                let lean = try #require(LeanKIRLabelVerifier.leanFailureIndices(
                    in: body, inlineOnly: inlineOnly, limit: limit
                ))
                let swift = LeanKIRLabelVerifier.fallbackFailureIndices(in: body, inlineOnly: inlineOnly, limit: limit)
                #expect(lean == swift)
                #expect(lean == Array(expected.prefix(limit)))
            }
        }

        let malformed: [KIRInstruction] = [.jump(Int32.min)]
        let lean = try #require(LeanKIRLabelVerifier.leanFailureIndices(in: malformed, inlineOnly: true, limit: 20))
        #expect(lean == [0])
        #expect(lean == LeanKIRLabelVerifier.fallbackFailureIndices(in: malformed, inlineOnly: true, limit: 20))
    }

    @Test
    func leanLabelsShareVerifierBudgetAndDiagnosticOrder() {
        let interner = StringInterner()
        let arena = KIRArena()
        let read = arena.appendExpr(.temporary(7), type: nil)
        let body: [KIRInstruction] = [
            .label(1), .jumpIfEqual(lhs: read, rhs: read, target: 2), .label(1),
        ] + (100 ..< 125).map { .jump(Int32($0)) }
        var first = KIRFunction(
            symbol: SymbolID(rawValue: 9000), name: interner.intern("first"), params: [],
            returnType: TypeID(rawValue: 0), body: body, isSuspend: false, isInline: false
        )
        first.instructionLocations = []
        let second = KIRFunction(
            symbol: SymbolID(rawValue: 9001), name: interner.intern("second"), params: [],
            returnType: TypeID(rawValue: 0), body: [.jump(1000)], isSuspend: false, isInline: false
        )
        let decls = [arena.appendDecl(.function(first)), arena.appendDecl(.function(second))]
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: decls)], arena: arena)

        let failures = KIRVerifier.verify(module: module, symbols: nil, interner: interner)
        let readFailure = "first: expression \(read.rawValue) is read but never defined in this function"
        let expected: [KIRVerificationFailure] = [
            .init(kind: .instructionLocationCountMismatch, message: "first: instructionLocations has 0 entries for 28 instructions"),
            .init(kind: .undefinedJumpTarget, message: "first: jumpIfEqual to undefined label 2"),
            .init(kind: .undefinedRegisterRead, message: readFailure),
            .init(kind: .undefinedRegisterRead, message: readFailure),
            .init(kind: .duplicateLabel, message: "first: duplicate label 1"),
        ] + (100 ..< 115).map {
            .init(kind: .undefinedJumpTarget, message: "first: jump to undefined label \($0)")
        } + [.init(kind: .undefinedJumpTarget, message: "second: jump to undefined label 1000")]
        #expect(failures == expected)
    }

    @Test
    func leanLabelsMatchSwiftOnLoweredKIR() throws {
        let ctx = try loweringContext(from: """
            fun choose(n: Int): Int {
                while (n < 0) return 1
                return if (n == 0) 2 else 3
            }
            """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let function = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration, ctx.interner.resolve(function.name) == "choose" else {
                return nil
            }
            return function
        }.first)
        #expect(function.body.contains { instruction in
            if case .label = instruction { return true }
            return false
        })
        #expect(function.body.contains { instruction in
            switch instruction {
            case .jump, .jumpIfEqual, .jumpIfNotNull: true
            default: false
            }
        })
        let lean = try #require(LeanKIRLabelVerifier.leanFailureIndices(
            in: function.body, inlineOnly: function.isInlineOnly, limit: 20
        ))
        let swift = LeanKIRLabelVerifier.fallbackFailureIndices(in: function.body, inlineOnly: function.isInlineOnly, limit: 20)
        #expect(lean.isEmpty)
        #expect(lean == swift)
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        // header: not inline-only, budget 4; one jump (kind 1) to undefined label 9 -> failure
        let input = KIRLabelVerificationInput(words: [0, 4, 0, 1, 9])
        let result = LeanParser.runScan(input)
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.failures == [0])
        // malformed row width -> invalid
        let malformed = LeanParser.runScan(KIRLabelVerificationInput(words: [0, 4, 0]))
        #expect(malformed?.valid == 0)
    }

}
private extension LeanKIRLabelVerifier {
    static func fallbackFailureIndices(in body: [KIRInstruction], inlineOnly: Bool, limit: Int) -> [Int] {
        guard limit > 0 else { return [] }
        let defined = Set(body.compactMap { instruction -> Int32? in
            if case let .label(id) = instruction { return id }
            return nil
        })
        var seen: Set<Int32> = []
        var failures: [Int] = []
        for (index, instruction) in body.enumerated() {
            switch instruction {
            case let .label(id):
                if !seen.insert(id).inserted { failures.append(index) }
            case let .jump(target):
                let external = inlineOnly && target != Int32.min && KIRExternalLoopJump.label(for: target) != nil
                if !external, !defined.contains(target) { failures.append(index) }
            case let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                if !defined.contains(target) { failures.append(index) }
            default:
                break
            }
            if failures.count == limit { break }
        }
        return failures
    }
}
#endif
