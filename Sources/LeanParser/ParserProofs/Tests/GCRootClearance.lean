import ParserProofs.GCRootClearance

namespace ParserProofs.GCRootClearance

example : clearancePlan [0, 1, 2] #[false, true, false] #[0, 1, 2] 3 = [0, 2] := by decide
example : clearancePlan [0, 1] #[false, false] #[0, 1] 2 = [0, 1] := by decide
example : clearancePlan [0, 1] #[false, false] #[0, 2] 2 = [0] := by decide
example : clearancePlan [1] #[false, false] #[0] 2 = [] := by decide

end ParserProofs.GCRootClearance
