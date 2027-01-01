#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LibraryInlineImportLabelTests {
    @Test(arguments: [Int32(10), Int32.min, Int32.max])
    func testParameterCallUsesTheSameLocalIdentityAsItsReference(raw: Int32) throws {
        let types = TypeSystem()
        let callback = types.make(.functionType(FunctionType(params: [], returnType: types.booleanType)))
        let name = "kotlin.helper.predicate"
        let encodedName = Data(name.utf8).base64EncodedString()
        var imported: KIRFunction?
        try withTemporaryFile(contents: """
        version=2
        params=1
        paramSymbols=\(raw),ignored
        body:
        const result=20 value=symbol:\(raw)
        call symbol=\(raw) calleeB64=a2tfZnVuY3Rpb25faW52b2tlXzA= args=[20] result=21 symbolFQNameB64=\(encodedName)
        returnValue value=21
        """, fileExtension: "kir") { path in
            imported = DataFlowSemaPhase.parseImportedInlineFunction(
                path: path, importedSymbol: SymbolID(rawValue: 100),
                signature: FunctionSignature(parameterTypes: [callback], returnType: types.booleanType),
                types: types, interner: StringInterner(), diagnostics: DiagnosticEngine(),
                resolver: ImportedSymbolResolver(externalLinkNameToSymbol: [:], importedSymbolByFQName: [name: SymbolID(rawValue: 900)])
            )
        }
        let function = try #require(imported)
        guard case let .constValue(_, .symbolRef(reference)) = function.body[0],
              case let .call(callee, _, _, _, _, _, _, _) = function.body[1]
        else {
            Issue.record("Expected a parameter reference followed by its invocation")
            return
        }
        #expect(reference == function.params[0].symbol)
        #expect(callee == reference)
        #expect(callee != SymbolID(rawValue: 900))
    }

    @Test
    func testImportedReifiedHigherOrderFunctionKeepsRawTokenParameter() throws {
        let types = TypeSystem()
        let callback = types.make(.functionType(FunctionType(params: [], returnType: types.stringType)))
        let signature = FunctionSignature(
            parameterTypes: [types.nullableAnyType, callback], returnType: types.anyType,
            typeParameterSymbols: [SymbolID(rawValue: 77)], reifiedTypeParameterIndices: [0]
        )
        var imported: KIRFunction?
        try withTemporaryFile(contents: """
        version=2
        params=3
        paramSymbols=10,11,12
        body:
        returnUnit
        """, fileExtension: "kir") { path in
            imported = DataFlowSemaPhase.parseImportedInlineFunction(
                path: path, importedSymbol: SymbolID(rawValue: 100), signature: signature,
                types: types, interner: StringInterner(), diagnostics: DiagnosticEngine(),
                resolver: ImportedSymbolResolver(externalLinkNameToSymbol: [:], importedSymbolByFQName: [:])
            )
        }
        let function = try #require(imported)
        #expect(function.params.map(\.type) == [types.nullableAnyType, callback, types.intType])
    }

    private func parseInlineArtifact(
        content: String,
        diagnostics: DiagnosticEngine = DiagnosticEngine()
    ) throws -> (function: KIRFunction?, diagnostics: DiagnosticEngine) {
        let types = TypeSystem()
        let interner = StringInterner()
        var resultFunction: KIRFunction?

        try withTemporaryFile(contents: content, fileExtension: "kir") { path in
            resultFunction = DataFlowSemaPhase.parseImportedInlineFunction(
                path: path,
                importedSymbol: SymbolID(rawValue: 100),
                signature: nil,
                types: types,
                interner: interner,
                diagnostics: diagnostics,
                resolver: ImportedSymbolResolver(externalLinkNameToSymbol: [:], importedSymbolByFQName: [:])
            )
        }
        return (resultFunction, diagnostics)
    }

    @Test(arguments: [("", false), ("version=1\n", false), ("version=2\n", true)])
    func testInlineArtifactRequiresCurrentVersion(header: String, isSupported: Bool) throws {
        let (function, diagnostics) = try parseInlineArtifact(
            content: header + "params=0\nbody:\nreturnUnit\n"
        )
        if isSupported {
            #expect(diagnostics.diagnostics.isEmpty)
            #expect(function?.body == [.returnUnit])
        } else {
            #expect(function == nil)
            #expect(diagnostics.hasError)
            #expect(diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-LIB-0037" && $0.message.contains("rebuild")
            })
        }
    }

    @Test(arguments: ["", "version=1\n", "version=2\nversion=1\n"])
    func testUnsupportedVersionPrecedesMalformedParameterWarning(header: String) throws {
        let (function, diagnostics) = try parseInlineArtifact(
            content: header + "params=1\nparamSymbols=2147483648\nbody:\nreturnUnit\n"
        )
        #expect(function == nil)
        #expect(diagnostics.hasError)
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LIB-0037"])
    }

    @Test(arguments: ["2147483648", "-2147483649", "9223372036854775807", "-9223372036854775808"])
    func testOutOfRangeParameterSymbolRejectsInlineBody(raw: String) throws {
        let (function, diagnostics) = try parseInlineArtifact(content: "version=2\nparams=1\nparamSymbols=10,\(raw)\nbody:\nreturnUnit\n")
        #expect(function == nil)
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" && $0.message.contains("signed 32-bit range") })
    }

    @Test(arguments: ["\n", "\r\n", "\u{2028}"])
    func testInlineBodySlicesKeepWhitespaceAndShiftedExpandedInstructions(newline: String) throws {
        let lines = [
            "version=2", "  version=2  ", "params=0", "  body:  ",
            "  const result=1 value=int:7  ", "  ", "\t copy from=1 to=2  ",
            "select condition=1 then=1 else=2 result=3", " ", "returnValue value=3",
        ]
        let (parsed, diagnostics) = try parseInlineArtifact(content: lines.joined(separator: newline))
        let function = try #require(parsed)
        #expect(diagnostics.diagnostics.isEmpty)
        func expr(_ raw: Int32) -> KIRExprID { KIRExprID(rawValue: 4_000_000 + raw) }
        #expect(function.body == [
            .constValue(result: expr(1), value: .intLiteral(7)),
            .copy(from: expr(1), to: expr(2)),
            .constValue(result: expr(3), value: .unit),
            .constValue(result: expr(900_000), value: .boolLiteral(false)),
            .jumpIfEqual(lhs: expr(1), rhs: expr(900_000), target: 900_000),
            .copy(from: expr(1), to: expr(3)), .jump(900_001), .label(900_000),
            .copy(from: expr(2), to: expr(3)), .label(900_001), .returnValue(expr(3)),
        ])
    }

    @Test(arguments: ["version=2\nparams=0", "version=2\nparams=0\nbody:\n  \n\t"])
    func testInlineMissingOrWhitespaceOnlyBodyStillReturnsUnit(content: String) throws {
        let (function, diagnostics) = try parseInlineArtifact(content: content)
        #expect(function?.body == [.returnUnit])
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func testInlineVersionInsideBodyIsInstructionFailureNotHeaderError() throws {
        let (function, diagnostics) = try parseInlineArtifact(
            content: "version=2\nparams=0\nbody:\nconst result=1 value=int:7\nversion=3\nreturnUnit"
        )
        #expect(function == nil)
        #expect(!diagnostics.hasError)
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LIB-0023"])
    }

    @Test
    func testFutureInlineArtifactVersionRaisesCompilationError() throws {
        // A future format can reuse old op spellings with different physical
        // conventions. Even an otherwise readable body must not be imported.
        let (function, diagnostics) = try parseInlineArtifact(
            content: "version=3\nparams=0\nbody:\nreturnUnit\n"
        )
        #expect(function == nil)
        #expect(diagnostics.hasError)
        #expect(diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-LIB-0037" && $0.message.contains("version '3'")
        })
    }

    @Test
    func testCleanupContinuationsSurviveParsingAndMaterialization() throws {
        let artifact = """
        version=2
        params=0
        body:
        beginNonLocalReturnScope value=500 target=10
        beginFinallyCleanup skipping=1
        endFinallyCleanup
        endNonLocalReturnScope
        label id=10
        resumeNonLocalReturn value=500
        returnUnit
        """
        let (parsed, diags) = try parseInlineArtifact(content: artifact)
        #expect(!diags.hasError)
        let function = try #require(parsed)
        var imported = [function.symbol: function]
        let arena = KIRArena()
        ImportedInlineKIRMaterializer.materialize(
            importedFunctions: &imported, arena: arena, types: TypeSystem(), interner: StringInterner()
        )
        let body = try #require(imported[function.symbol]?.body)
        guard case let .beginNonLocalReturnScope(slot, target, _) = body[0] else {
            Issue.record("Expected cleanup scope")
            return
        }
        #expect(slot.rawValue != 500)
        #expect(arena.expr(slot) != nil)
        #expect(target == 10)
        #expect(body[1] == .beginFinallyCleanup(skipping: 1))
        #expect(body[5] == .resumeNonLocalReturn(slot))
    }

    @Test
    func testPrivateReturnTargetKeepsLinkIdentity() throws {
        let link = "private_inline_value"
        let encoded = Data(link.utf8).base64EncodedString()
        let artifact = """
        version=2
        params=0
        body:
        beginNonLocalReturnScope value=500 target=10 functionB64=\(encoded)
        nonLocalReturn value=501 targetB64=\(encoded)
        endNonLocalReturnScope
        label id=10
        returnUnit
        """
        let (parsed, diags) = try parseInlineArtifact(content: artifact)
        #expect(!diags.hasError)
        let function = try #require(parsed)
        guard case let .beginNonLocalReturnScope(_, _, target) = function.body[0],
              case let .nonLocalReturn(_, returnTarget) = function.body[1] else {
            Issue.record("Expected named return scope and return")
            return
        }
        #expect(target != nil)
        #expect(target == returnTarget)
        guard case .importedFunction = target else {
            Issue.record("Expected private inline target link")
            return
        }
    }

    @Test(arguments: ["nonLocalReturnUnit targetB64=%%%", "call calleeB64=Zg== args=[0,4294967296]", "call calleeB64=Zg== args=[2147483648]", "virtualCall calleeB64=Zg== receiver=0 dispatch=vtable:0 args=[-2147483649]", "virtualCall calleeB64=Zg== receiver=0 dispatch=vtable:0 args=[9223372036854775807]"])
    func testMalformedReturnTargetOrCallArgumentsRejectInlineBody(instruction: String) throws {
        let (function, diags) = try parseInlineArtifact(content: "version=2\nparams=0\nbody:\n\(instruction)\n")
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test(arguments: ["args=[-2147483648,ignored,2147483647,-2147483648]", "args=[]", ""]) func testSignedInlineCallArgumentsKeepExpressionIdentityAndLegacyListPolicy(args: String) throws {
        let (function, diags) = try parseInlineArtifact(content: "version=2\nparams=0\nbody:\nconst result=-2147483648 value=unit\nconst result=2147483647 value=unit\ncall calleeB64=Zg== \(args)\nvirtualCall calleeB64=Zg== receiver=0 dispatch=vtable:0 \(args)\nreturnUnit\n")
        let body = try #require(function?.body)
        try #require(body.count == 5)
        guard case let .constValue(low, _) = body[0], case let .constValue(high, _) = body[1], case let .call(_, _, arguments, _, _, _, _, _) = body[2], case let .virtualCall(_, _, _, virtualArguments, _, _, _, _) = body[3] else { Issue.record("Expected both call forms and definitions"); return }
        #expect(arguments == (args.contains("ignored") ? [low, high, low] : []) && virtualArguments == arguments && diags.diagnostics.isEmpty)
    }

    @Test
    func testDefinedLabelAtInt32MaxIsRejectedWithDiagnostic() throws {
        let artifact = """
        version=2
        params=0
        body:
        label id=\(Int32.max)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test(arguments: [Int32.min, -1, Int32.max])
    func testOutOfRangeJumpTargetIsRejectedWithDiagnostic(target: Int32) throws {
        let artifact = """
        version=2
        params=0
        body:
        jump target=\(target)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testJumpIfEqualTargetAtInt32MaxIsRejectedWithDiagnostic() throws {
        let artifact = """
        version=2
        params=0
        body:
        jumpIfEqual lhs=1 rhs=2 target=\(Int32.max)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testJumpIfNotNullTargetAtInt32MaxIsRejectedWithDiagnostic() throws {
        let artifact = """
        version=2
        params=0
        body:
        jumpIfNotNull value=1 target=\(Int32.max)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testNegativeLabelIsRejectedWithDiagnostic() throws {
        let artifact = """
        version=2
        params=0
        body:
        label id=-1
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testMaxSupportedLabelIsAccepted() throws {
        let maxLabel = InlineLabelAllocator.maxSupportedLabel
        let artifact = """
        version=2
        params=0
        body:
        label id=\(maxLabel)
        jump target=\(maxLabel)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function != nil)
        #expect(!diags.hasError)
        #expect(diags.diagnostics.filter { $0.code == "KSWIFTK-LIB-0023" }.isEmpty)
        #expect(function?.body.contains(where: {
            if case let .label(id) = $0 { return id == maxLabel }
            return false
        }) == true)
        #expect(function?.body.contains(where: {
            if case let .jump(target) = $0 { return target == maxLabel }
            return false
        }) == true)
    }
}

extension LibraryInlineImportLabelTests {
    @Test
    func testInlineOperatorTagsPreserveEveryOperationAndRejectMalformedTags() throws {
        let binary: [(String, KIRBinaryOp)] = [
            ("add", .add), ("subtract", .subtract), ("multiply", .multiply), ("divide", .divide),
            ("modulo", .modulo), ("equal", .equal), ("notEqual", .notEqual), ("lessThan", .lessThan),
            ("lessOrEqual", .lessOrEqual), ("greaterThan", .greaterThan), ("greaterOrEqual", .greaterOrEqual),
            ("logicalAnd", .logicalAnd), ("logicalOr", .logicalOr),
        ]
        let unary: [(String, KIRUnaryOp)] = [
            ("not", .not), ("unaryPlus", .unaryPlus), ("unaryMinus", .unaryMinus),
        ]
        func expr(_ raw: Int32) -> KIRExprID { KIRExprID(rawValue: 4_000_000 + raw) }
        let prefix = "version=2\nparams=0\nbody:\n"
        let input = binary.map { "binary op=\($0.0) lhs=1 rhs=2 result=3" }
            + unary.map { "unary op=\($0.0) operand=1 result=3" } + ["returnUnit"]
        let (parsed, diagnostics) = try parseInlineArtifact(content: prefix + input.joined(separator: "\n"))
        let function = try #require(parsed)
        #expect(diagnostics.diagnostics.isEmpty)
        let expected: [KIRInstruction] = binary.map { .binary(op: $0.1, lhs: expr(1), rhs: expr(2), result: expr(3)) }
            + unary.map { .unary(op: $0.1, operand: expr(1), result: expr(3)) } + [.returnUnit]
        #expect(function.body == expected)
        for invalid in [
            "binary lhs=1 rhs=2 result=3", "unary operand=1 result=3",
            "binary op= lhs=1 rhs=2 result=3", "unary op= operand=1 result=3",
            "binary op=not lhs=1 rhs=2 result=3", "unary op=add operand=1 result=3",
            "binary op=ADD lhs=1 rhs=2 result=3", "unary op=Not operand=1 result=3",
            "binary op=add: lhs=1 rhs=2 result=3", "unary op=not_ operand=1 result=3",
            "binary op=add\u{301} lhs=1 rhs=2 result=3", "unary op=not\u{200d} operand=1 result=3",
        ] {
            let (function, diagnostics) = try parseInlineArtifact(content: prefix + invalid + "\nreturnUnit\n")
            #expect(function == nil, "\(invalid)")
            #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" }, "\(invalid)")
        }
    }

    @Test
    func testInlineLiteralTagPayloadsPreserveValues() throws {
        let interner = StringInterner()
        let fqName = "sample.member"
        let encodedName = Data(fqName.utf8).base64EncodedString()
        let encodedValue = Data("é:🧪".utf8).base64EncodedString()
        let resolved = SymbolID(rawValue: 900)
        let rows: [(String, KIRExprKind)] = [
            ("unit", .unit), ("null", .null),
            ("int:-42", .intLiteral(-42)), ("long:9223372036854775807", .longLiteral(Int64.max)),
            ("uint:4294967295", .uintLiteral(4294967295)), ("ulong:18446744073709551615", .ulongLiteral(UInt64.max)),
            ("float:1.25", .floatLiteral(1.25)), ("double:-2.5", .doubleLiteral(-2.5)),
            ("char:128512", .charLiteral(128512)),
            ("bool:1", .boolLiteral(true)), ("bool:true", .boolLiteral(true)),
            ("bool:", .boolLiteral(false)), ("bool:true:extra", .boolLiteral(false)),
            ("stringB64:\(encodedValue)", .stringLiteral(interner.intern("é:🧪"))),
            ("stringB64:", .stringLiteral(interner.intern(""))),
            ("symbol:-7", .symbolRef(SymbolID(rawValue: -7))),
            ("symbolFQNameB64:\(encodedName)", .symbolRef(resolved)),
            ("temp:17", .temporary(17)),
            ("externB64:\(encodedValue)", .externSymbolAddress(interner.intern("é:🧪"))),
            ("extern:lib:member", .externSymbolAddress(interner.intern("lib:member"))),
            ("extern:", .externSymbolAddress(interner.intern(""))),
        ]
        let body = rows.enumerated().map { index, row in
            "const result=\(index) value=\(row.0)"
        }.joined(separator: "\n")
        let diagnostics = DiagnosticEngine()
        try withTemporaryFile(contents: "version=2\nparams=0\nbody:\n" + body + "\nreturnUnit\n", fileExtension: "kir") { path in
            let function = try #require(DataFlowSemaPhase.parseImportedInlineFunction(
                path: path, importedSymbol: SymbolID(rawValue: 100), signature: nil,
                types: TypeSystem(), interner: interner, diagnostics: diagnostics,
                resolver: ImportedSymbolResolver(externalLinkNameToSymbol: [:], importedSymbolByFQName: [fqName: resolved])
            ))
            let actual = function.body.compactMap { instruction -> KIRExprKind? in
                guard case let .constValue(_, value) = instruction else { return nil }
                return value
            }
            #expect(actual == rows.map { $0.1 })
            #expect(function.body.last == .returnUnit)
        }
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        "integer:1", "int:1:2", "int:", "int:9223372036854775808",
        "uint:-1", "symbol:2147483648", "temp:", "double:x",
        "stringB64:%%%", "externB64:%%%", "symbolFQNameB64:bm9uZQ==",
        "unit:", "null:0", "extern:\u{0301}x", "e\u{0301}xtern:x",
        "symbolFQNameB64x:abc", "prefix-without-colon",
    ])
    func testMalformedInlineLiteralTagsRejectBody(_ token: String) throws {
        let diagnostics = DiagnosticEngine()
        try withTemporaryFile(
            contents: "version=2\nparams=0\nbody:\nconst result=0 value=\(token)\nreturnUnit\n",
            fileExtension: "kir"
        ) { path in
            let function = DataFlowSemaPhase.parseImportedInlineFunction(
                path: path, importedSymbol: SymbolID(rawValue: 100), signature: nil,
                types: TypeSystem(), interner: StringInterner(), diagnostics: diagnostics,
                resolver: ImportedSymbolResolver(externalLinkNameToSymbol: [:], importedSymbolByFQName: [:])
            )
            #expect(function == nil)
        }
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }
}
#endif
