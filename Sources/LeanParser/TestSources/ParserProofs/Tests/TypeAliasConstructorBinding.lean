import ParserProofs.TypeAliasConstructorBinding

open ParserProofs.TypeAliasConstructorBinding

example :
    plan 3 #[true, false, true] #[10, 11, 12, 20, 21] #[2, 20, 4, 20]
      = #[⟨0, .owner 0⟩, ⟨2, .owner 2⟩, ⟨3, .specialized 3⟩] := by native_decide

example :
    plan 0 #[true, true] #[10] #[10]
      = #[⟨0, .owner 0⟩, ⟨0, .specialized 0⟩] := by native_decide
