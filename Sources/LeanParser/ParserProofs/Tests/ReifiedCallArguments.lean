import ParserProofs.Runtime.ReifiedCallArguments

namespace ParserProofs.Tests.ReifiedCallArguments

open ParserProofs.ReifiedCallArguments

private def intersectionArgument : Argument := ⟨false, some ⟨2, 0, 0⟩⟩

example : plan true [
    ⟨false, some intersectionArgument⟩,
    ⟨true, none⟩,
    ⟨false, some intersectionArgument⟩,
    ⟨true, some ⟨true, some ⟨2, 1, 1⟩⟩⟩,
    ⟨true, some intersectionArgument⟩
  ] = [some .intersection, none, none, some .capture, some .intersection] := by decide

example : diagnose false 0 ⟨false, some intersectionArgument⟩ = none := by decide
example : diagnose false 0 ⟨true, some ⟨false, none⟩⟩ = none := by decide
example : diagnose false 0 ⟨true, some ⟨false, some ⟨1, 0, 0⟩⟩⟩ = some .intersection := by decide
example : diagnose false 0 ⟨true, some ⟨false, some ⟨2, 1, 0⟩⟩⟩ = some .intersection := by decide
example : diagnose false 0 ⟨true, some ⟨false, some ⟨3, 1, 1⟩⟩⟩ = some .intersection := by decide

example : (ParserProofs.Runtime.ReifiedCallArguments.run {
    parameterFacts := #[0, 1, 0, 3, 0, 0, 1, 1, 1, 3, 1, 1, 1, 1, 0, 3, 1, 1],
    isKotlinArrayOf := true
  }).words = #[2, 1, 0] := by decide

end ParserProofs.Tests.ReifiedCallArguments
