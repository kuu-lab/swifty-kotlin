import ParserProofs.Runtime.ArrayClassLiteralFFI

namespace ParserProofs.Tests.ArrayClassLiteral

open ParserProofs.ArrayClassLiteral

example : accepts [1, 0, 1, 3] = true := rfl
example : accepts [1, 0, 1, 0, 1, 1, 0] = true := rfl
example : accepts [1, 0, 1, 0, 1, 2, 1] = true := rfl
example : accepts [1, 0, 1, 0, 1, 2, 0] = false := rfl
example : accepts [1, 0, 1, 0, 1, 4] = false := rfl
example : accepts [1, 0, 1, 5] = false := rfl
example : accepts [1, 0, 2, 3] = false := rfl
example : accepts [1, 0, 1, 0, 0] = false := rfl
example : accepts [1, 0, 1, 1, 1] = false := rfl
example : accepts [1, 1, 1, 3] = false := rfl
example : accepts [1, 0, 1] = false := rfl

open ParserProofs.Runtime.ArrayClassLiteralFFI

example : (run ⟨#[]⟩).accepted = 0 := by decide +kernel
example : (run ⟨#[1, 0, 1, 0, 1, 2, 1]⟩).accepted = 1 := by decide +kernel
example : (run ⟨#[1, 0, 1, 0, 1, 2, 0]⟩).accepted = 0 := by decide +kernel
example : (run ⟨#[1, 0, 1, 18446744073709551615]⟩).accepted = 0 := by decide +kernel

end ParserProofs.Tests.ArrayClassLiteral
