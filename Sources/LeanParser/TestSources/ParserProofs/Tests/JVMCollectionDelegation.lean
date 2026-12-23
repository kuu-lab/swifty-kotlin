import ParserProofs.Runtime.JVMCollectionDelegationRuntime

namespace ParserProofs.Tests.JVMCollectionDelegation

open ParserProofs.Runtime.JVMCollectionDelegation

#guard (run ⟨#[10, 10, 0, 11, 5, 11, 2, 11, 1, 12, 32, 13, 96], 1⟩).actions ==
    #[0, 0, 1, 0, 3, 4]

end ParserProofs.Tests.JVMCollectionDelegation
