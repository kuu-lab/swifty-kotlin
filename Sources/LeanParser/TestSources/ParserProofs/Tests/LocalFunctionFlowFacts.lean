import ParserProofs.Runtime.LocalFunctionFlowFacts

namespace ParserProofs.Tests.LocalFunctionFlowFacts

open ParserProofs.LocalFunctionFlowFacts
open ParserProofs.Runtime.LocalFunctionFlowFacts

example : inherits true (.mutableLocal true) [true, true] = true := rfl
example : inherits true (.mutableLocal false) [true] = false := rfl
example : inherits true (.immutableLocal true) [true] = false := rfl
example : inherits true (.immutableLocal false) [] = true := rfl
example : inherits false (.immutableLocal false) [] = false := rfl
example : inherits true (.property false) [] = false := rfl
example : inherits true (.property true) [] = true := rfl
example : inherits true .receiver [true, false, true] = false := rfl
example : inherits true .unsupported [] = false := rfl

example : (run ⟨#[1, 3, 0, 0, 1, 0, 1, 3, 1, 0, 1, 1, 1, 0, 1, 1], 3⟩).inherited
    = #[1, 0, 1] := by native_decide
example : (run ⟨#[1, 3, 0, 2, 1], 1⟩).inherited = #[] := by native_decide
example : (run ⟨#[1, 3, 0, 0, 1], 1⟩).inherited = #[] := by native_decide
example : (run ⟨#[1, 5, 0, 0], 1⟩).inherited = #[] := by native_decide

end ParserProofs.Tests.LocalFunctionFlowFacts
