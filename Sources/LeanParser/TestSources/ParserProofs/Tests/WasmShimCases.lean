import ParserProofs.WasmReceiverShim
import ParserProofs.WasmStringShim

namespace ParserProofs.Tests.WasmShimCases

section WasmReceiverShim

open ParserProofs.WasmReceiverShim

#guard select "kotlin.Lazy" "getValue" 3 == some "kk_lazy_get_value"
#guard select "kotlin.Lazy" "getValue" 1 == none
#guard select "kotlin.Result" "equals" 2 == some "kk_runtime_result_equals"
#guard select "kotlin.collections.Map" "get" 1 == none
#guard select "example.Result" "getOrNull" 1 == none

end WasmReceiverShim

section WasmStringShim

open ParserProofs.WasmStringShim

#guard select "contains$default" 4 true == some "__kk_wasm_string_contains_char_ic"
#guard select "lastIndexOf$default" 4 true == some "__kk_wasm_string_last_index_of_char_nostart"
#guard select "startsWith$default" 5 true == some "__kk_wasm_string_starts_with_at"
#guard select "joinToString" 6 false == some "__kk_string_joinToString"
#guard select "joinToString$default" 7 false == some "__kk_wasm_join_to_string_full"
#guard select "contains" 4 true == none

end WasmStringShim

end ParserProofs.Tests.WasmShimCases
