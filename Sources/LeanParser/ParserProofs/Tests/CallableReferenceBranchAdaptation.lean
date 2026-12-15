import ParserProofs.CallableReferenceBranchAdaptation

open ParserProofs.CallableReferenceBranchAdaptation

example : plans true 1 1 [⟨false, true, true, [.block 11, .block 12, .functionReference 13]⟩] =
    [⟨0, 13, [12, 11]⟩] := by
  native_decide

example : plans true 2 2 [
    ⟨false, true, true, [.functionReference 21]⟩,
    ⟨false, true, true, [.block 30, .functionReference 31]⟩
  ] = [⟨0, 21, []⟩, ⟨1, 31, [30]⟩] := by
  native_decide
