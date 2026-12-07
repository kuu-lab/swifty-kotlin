@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    private func legacyIsBoxName(_ name: String) -> Bool {
        name.hasPrefix("kk_box_")
    }

    private func legacyIsUnboxName(_ name: String) -> Bool {
        name.hasPrefix("kk_unbox_")
    }

    private func legacyBoxHelperName(for name: String) -> String? {
        switch name {
        case "kk_box_double", "kk_box_double_static":
            "__kk_wasm_box_double_nullable"
        case "kk_box_double_nonnull", "kk_box_double_nonnull_static":
            "__kk_wasm_box_double"
        case "kk_box_long_nonnull", "kk_box_long_nonnull_static":
            "__kk_wasm_box_long_sentinel"
        case "kk_box_ulong_nonnull", "kk_box_ulong_nonnull_static":
            "__kk_wasm_box_ulong_sentinel"
        case "kk_box_float", "kk_box_float_static":
            "__kk_wasm_box_float"
        default:
            nil
        }
    }

    private func legacyUnboxHelperName(for name: String) -> String? {
        switch name {
        case "kk_unbox_double", "kk_unbox_double_static",
             "kk_unbox_double_nonnull", "kk_unbox_double_nonnull_static":
            "__kk_wasm_unbox_double"
        case "kk_unbox_long", "kk_unbox_long_static",
             "kk_unbox_long_nonnull", "kk_unbox_long_nonnull_static":
            "__kk_wasm_unbox_long"
        case "kk_unbox_ulong", "kk_unbox_ulong_static",
             "kk_unbox_ulong_nonnull", "kk_unbox_ulong_nonnull_static":
            "__kk_wasm_unbox_ulong"
        case "kk_unbox_float", "kk_unbox_float_static":
            "__kk_wasm_unbox_float"
        default:
            nil
        }
    }

    private var boxUnboxParityNames: [String] {
        [
            "",
            "kk",
            "kk_",
            "kk_box",
            "kk_box_",
            "kk_box_unknown",
            "kk_box_double",
            "kk_box_double_static",
            "kk_box_double_nonnull",
            "kk_box_double_nonnull_static",
            "kk_box_long_nonnull",
            "kk_box_long_nonnull_static",
            "kk_box_ulong_nonnull",
            "kk_box_ulong_nonnull_static",
            "kk_box_float",
            "kk_box_float_static",
            "kk_box_double_suffix",
            "kk_box_é",
            "kk_unbox",
            "kk_unbox_",
            "kk_unbox_unknown",
            "kk_unbox_double",
            "kk_unbox_double_static",
            "kk_unbox_double_nonnull",
            "kk_unbox_double_nonnull_static",
            "kk_unbox_long",
            "kk_unbox_long_static",
            "kk_unbox_long_nonnull",
            "kk_unbox_long_nonnull_static",
            "kk_unbox_ulong",
            "kk_unbox_ulong_static",
            "kk_unbox_ulong_nonnull",
            "kk_unbox_ulong_nonnull_static",
            "kk_unbox_float",
            "kk_unbox_float_static",
            "kk_unbox_double_suffix",
            "kk_unbox_é",
            "xkk_box_double",
            "KK_BOX_DOUBLE",
            "__kk_wasm_box_double",
            "__kk_wasm_unbox_double",
        ]
    }

    @Test
    func boxUnboxClassificationAndHelpersMatchLegacyBoundaryCorpus() {
        for name in boxUnboxParityNames {
            #expect(WasmRuntimeHelpers.isBoxName(name) == legacyIsBoxName(name), "box family: \(name)")
            #expect(WasmRuntimeHelpers.isUnboxName(name) == legacyIsUnboxName(name), "unbox family: \(name)")
            #expect(WasmRuntimeHelpers.boxHelperName(for: name) == legacyBoxHelperName(for: name), "box helper: \(name)")
            #expect(WasmRuntimeHelpers.unboxHelperName(for: name) == legacyUnboxHelperName(for: name), "unbox helper: \(name)")

            let classification = classifyWasmBoxUnboxNameWithLean(name)
            let expectedFamily: LeanWasmBoxUnboxFamily = legacyIsBoxName(name)
                ? .box
                : legacyIsUnboxName(name) ? .unbox : .none
            let expectedHelper = expectedFamily == .box
                ? legacyBoxHelperName(for: name)
                : expectedFamily == .unbox ? legacyUnboxHelperName(for: name) : nil
            #expect(classification?.family == expectedFamily, "Lean family: \(name)")
            #expect(classification?.helper == expectedHelper, "Lean helper: \(name)")
            if legacyIsBoxName(name) || legacyIsUnboxName(name) {
                #expect(WasmRuntimeHelpers.isInlineCallee(name), "box/unbox family members stay inline: \(name)")
            }
        }

        #expect(!WasmRuntimeHelpers.isInlineCallee("ordinary_name"))
        #expect(!WasmRuntimeHelpers.isInlineCallee("__kk_wasm_box_double"))
        #expect(!WasmRuntimeHelpers.isInlineCallee("__kk_wasm_unbox_double"))
    }

    @Test
    func boxUnboxInlineEmissionPreservesKnownAndUnknownHelperShapes() {
        var knownBox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_box_double", code: &knownBox.code,
            ctx: knownBox.emission.ctx, emission: knownBox.emission
        )
        #expect(knownBox.code.bytes == [WasmOpcode.call, 0])

        var unknownBox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_box_unknown", code: &unknownBox.code,
            ctx: unknownBox.emission.ctx, emission: unknownBox.emission
        )
        #expect(unknownBox.code.bytes.isEmpty)

        var knownUnbox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_unbox_float", code: &knownUnbox.code,
            ctx: knownUnbox.emission.ctx, emission: knownUnbox.emission
        )
        #expect(knownUnbox.code.bytes == [WasmOpcode.call, 0])

        var unknownUnbox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_unbox_unknown", code: &unknownUnbox.code,
            ctx: unknownUnbox.emission.ctx, emission: unknownUnbox.emission
        )
        #expect(unknownUnbox.code.bytes.isEmpty)
    }

    private func makeBoxUnboxEmission() -> (emission: WasmFunctionEmission, code: WasmCode) {
        let interner = StringInterner()
        let arena = KIRArena()
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("boxUnboxProbe"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: [],
            isSuspend: false,
            isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])],
            arena: arena
        )
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.thrownGlobal = context.module.addGlobal(initialValue: 0, name: "thrown")
        context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
        context.dataEndGlobal = context.module.addGlobal(initialValue: 0, name: "dataEnd")
        return (WasmFunctionEmission(ctx: context, function: function), WasmCode())
    }
}
