@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func stringShimSelectsOverloadsAndArityBoundaries() {
        let cases: [(String, Int, Bool, String?)] = [
            ("joinToString", 6, false, "__kk_string_joinToString"),
            ("joinToString$default", 7, false, "__kk_wasm_join_to_string_full"),
            ("lastIndexOf$default", 4, true, "__kk_wasm_string_last_index_of_char_nostart"),
            ("lastIndexOf$default", 4, false, "__kk_wasm_string_last_index_of_nostart"),
            ("lastIndexOf$default", 5, true, "__kk_wasm_string_last_index_of_char"),
            ("lastIndexOf$default", 5, false, "__kk_wasm_string_last_index_of"),
            ("startsWith$default", 4, true, "__kk_wasm_string_starts_with_char"),
            ("startsWith$default", 5, true, "__kk_wasm_string_starts_with_at"),
            ("contains$default", 4, true, "__kk_wasm_string_contains_char_ic"),
            ("replaceFirst$default", 5, false, "__kk_wasm_string_replace_first"),
            ("substringBeforeLast$default", 4, true, "__kk_wasm_string_substring_before_last_char"),
            ("split$default", 4, true, "__kk_wasm_string_split"),
            ("indexOf", 4, true, nil),
            ("contains$default\0", 4, true, nil),
            ("other$default", 4, false, nil),
        ]
        for (name, count, char, expected) in cases {
            let actual = selectWasmStringShimWithLean(name: name, argumentCount: count, isChar: char)
            #expect(actual == expected, "\(name), arity \(count), Char \(char)")
        }
    }

    @Test
    func stringShimResolvesSymbolLessForwarder() {
        let module = KIRModule(files: [], arena: KIRArena())
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.helperIndexByName["__kk_string_joinToString/4"] = 41
        let join = context.resolveCallee(
            name: "joinToString", symbol: nil, argumentCount: 4, argumentTypes: [nil, nil, nil, nil]
        )
        if case let .emittedHelper(index) = join {
            #expect(index == 41)
        } else {
            Issue.record("Expected the short join helper without a default suffix")
        }

        context.helperIndexByName["__kk_wasm_string_last_index_of_nostart/4"] = 42
        let resolution = context.resolveCallee(
            name: "lastIndexOf$default", symbol: nil, argumentCount: 4, argumentTypes: [nil, nil, nil, nil]
        )
        if case let .emittedHelper(index) = resolution {
            #expect(index == 42)
        } else {
            Issue.record("Expected the no-start string helper")
        }
    }
}
