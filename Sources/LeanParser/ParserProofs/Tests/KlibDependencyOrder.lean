import ParserProofs.KlibDependencyOrder

open ParserProofs.KlibDependencyOrder

example :
    plan #[⟨2, #[4, 3, 0, 4, 1]⟩, ⟨3, #[2, 5]⟩, ⟨3, #[6]⟩] 0 (some 1) =
      [3, 9, 1, 6, 0] := by
  native_decide

example :
    plan #[⟨2, #[1, 1]⟩, ⟨1, #[3]⟩] 0 (some 1) = [4, 1, 0] := by
  native_decide

example :
    plan #[⟨2, #[1, 0, 1]⟩] 0 none = [1, 3, 0] := by
  native_decide
