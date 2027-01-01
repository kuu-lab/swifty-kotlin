import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test
    func flatStringEqualityDistinguishesEmptyStringsFromNull() throws {
        let arena = KIRArena()
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations(
            [
                ("literal", "__kk_string_literal_from_utf8", 2),
                ("equals", "__kk_string_equals_flat", 2),
            ],
            arena: arena, type: TypeSystem().anyType, interner: interner,
            declarations: &declarations, buildWrapper: makeFunction
        )
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const { literal, equals } = instance.exports;
        const empty = literal(0n, 0n);
        const another = literal(0n, 0n);
        assert.notEqual(empty, another);
        assert.equal(equals(empty, another), 1n);
        for (const absent of [0n, -(1n << 63n)]) {
            assert.equal(equals(absent, absent), 1n);
            assert.equal(equals(absent, empty), 0n);
            assert.equal(equals(empty, absent), 0n);
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
    }
}
