import ParserProofs.InterpreterGraph

namespace ParserProofs.Tests.InterpreterGraph

open ParserProofs.InterpreterGraph

example : analyze [⟨false, [⟨0,0,0⟩]⟩, ⟨false, [⟨5,0,0⟩]⟩] 0 = success := by native_decide
example : analyze [⟨false, [⟨7,2,0⟩]⟩, ⟨false, [⟨7,1,0⟩]⟩] 0 = success := by native_decide
example : analyze [⟨false, [⟨7,2,0⟩, ⟨7,3,0⟩]⟩, ⟨false, [⟨5,0,0⟩]⟩,
    ⟨false, [⟨4,0,77⟩]⟩] 0 = failure 2 0 4 77 := by native_decide
example : analyze [⟨true, []⟩] 0 = failure 0 65535 6 0 := by native_decide

end ParserProofs.Tests.InterpreterGraph
