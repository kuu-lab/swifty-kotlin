import ParserProofs.GCRootClearance

namespace ParserProofs.GCRootClearance

example : clearancePlan [1, 2, 3, 4] [2] [(1, 0), (2, 1), (3, 3), (4, 1)] 3 = [1, 4] := rfl
example : clearancePlan [1, 2] [] [(1, 0), (2, 1)] 2 = [1, 2] := rfl
example : clearancePlan [1, 2] [] [(1, 0), (2, 2)] 2 = [1] := rfl
example : clearancePlan [1] [] [] 2 = [] := rfl

end ParserProofs.GCRootClearance
