import ParserProofs.SemaObjectsVisibility

namespace ParserProofs.Tests.OptInFirstDiagnostics

open ParserProofs.OptInFirstDiagnostics

example : choose [1,0,1,0, 2,0,0,1] 2 = [1,1] :=
  consented_markers_are_omitted_instance

example : choose [7,0,0,0, 7,0,0,1, 3,0,0,1, 7,0,0,0] 4 = [0,0,2,1] :=
  first_occurrence_wins_in_input_order_instance

example : choose [1,0,0] 1 = [] := by decide

end ParserProofs.Tests.OptInFirstDiagnostics
