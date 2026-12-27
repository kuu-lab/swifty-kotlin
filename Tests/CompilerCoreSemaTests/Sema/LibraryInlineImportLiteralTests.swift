#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension LibraryInlineImportLabelTests {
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
        try withTemporaryFile(contents: "params=0\nbody:\n" + body + "\nreturnUnit\n", fileExtension: "kir") { path in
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
            contents: "params=0\nbody:\nconst result=0 value=\(token)\nreturnUnit\n",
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
