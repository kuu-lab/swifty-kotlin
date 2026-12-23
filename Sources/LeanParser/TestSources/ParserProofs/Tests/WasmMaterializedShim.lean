import ParserProofs.Runtime.WasmSymbolResolutionRuntime

namespace ParserProofs.Tests.WasmMaterializedShim

open ParserProofs.Runtime.WasmMaterializedShim

example : (run ⟨1, 1, 1, 0⟩).probeOrder = 0o54321 := by decide

end ParserProofs.Tests.WasmMaterializedShim
