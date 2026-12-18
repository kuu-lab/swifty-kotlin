import ParserProofs.Runtime.SetterParameter

namespace ParserProofs.Tests.SetterParameter

open ParserProofs.Runtime.SetterParameter

example : run ⟨#[0, 6]⟩ = ⟨0, 0, #[]⟩ := by native_decide
example : run ⟨#[1, 2, 6]⟩ = ⟨0, 0, #[]⟩ := by native_decide
example : run ⟨#[1, 0, 6, 1, 3, 5, 6, 4, 2, 6, 5, 6, 2]⟩ =
    ⟨10, 0, #[2, 3, 9]⟩ := by native_decide
example : run ⟨#[1, 6, 0, 5, 2, 6]⟩ = ⟨2, 5, #[]⟩ := by native_decide
example : run ⟨#[1, 0, 5]⟩ = ⟨0, 3, #[2]⟩ := by native_decide

end ParserProofs.Tests.SetterParameter
