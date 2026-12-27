import ParserProofs.Runtime.JVMCollectionDelegationRuntime

section

namespace ParserProofs.Tests.JVMCollectionDelegation

open ParserProofs.Runtime.JVMCollectionDelegation

#guard (run ⟨#[10, 10, 0, 11, 5, 11, 2, 11, 1, 12, 32, 13, 96], 1⟩).actions ==
    #[0, 0, 1, 0, 3, 4]

end ParserProofs.Tests.JVMCollectionDelegation

end

section

/-! ## Collection property aliases -/

namespace ParserProofs.Runtime.JVMCollectionPropertyAliases

theorem runtimeSizeAliasIgnoresDelegation (hasDelegate : Bool) :
    (mode true hasDelegate "kotlin/collections/AbstractMap").map (fun (access, aliasFor) => (access, aliasFor 1)) =
      some (0x11, 2) := by
  rfl

theorem userAliasRequiresDelegation (owner : String) :
    mode false false owner = none := by
  rfl

example : select delegatedAliasName
    #[(1, 0), (4, 1)] #[(2, 0), (2, 1), (2, 1), (3, 0), (5, 2), (7, 3), (0, 4)] =
    #[0, 1, 0, 4, 6, 8, 0] := by native_decide

end ParserProofs.Runtime.JVMCollectionPropertyAliases

end
