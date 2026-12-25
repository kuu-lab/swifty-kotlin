import ParserProofs.Runtime.JVMCollectionDelegationRuntime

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
