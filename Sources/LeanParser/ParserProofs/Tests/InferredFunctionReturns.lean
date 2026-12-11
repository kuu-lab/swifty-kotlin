import ParserProofs.InferredFunctionReturns

namespace ParserProofs.Tests.InferredFunctionReturns

open ParserProofs.InferredFunctionReturns

#guard chooseStart ⟨true, false, false, false⟩ == .eager
#guard chooseStart ⟨true, false, false, true⟩ == .eager
#guard chooseStart ⟨false, false, false, false⟩ == .skip
#guard chooseStart ⟨true, true, false, false⟩ == .skip
#guard chooseStart ⟨true, false, true, false⟩ == .skip

#guard chooseProbe ⟨false, false⟩ == .keep
#guard chooseProbe ⟨true, false⟩ == .rollback
#guard chooseProbe ⟨true, true⟩ == .keep

#guard chooseRecursion ⟨false, false, false⟩ == .inactive
#guard chooseRecursion ⟨true, false, false⟩ == .inactive
#guard chooseRecursion ⟨true, true, false⟩ == .deferAndDiagnose
#guard chooseRecursion ⟨true, true, true⟩ == .deferOnly

end ParserProofs.Tests.InferredFunctionReturns
