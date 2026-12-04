set_option warningAsError true

namespace ParserProofs.OrphanActualDiagnostics

def shouldDiagnose (hasSite bundledStdlib actualParent sameNameExpect : Bool) : Bool :=
  hasSite && !bundledStdlib && !actualParent && !sameNameExpect

theorem shouldDiagnose_iff (hasSite bundledStdlib actualParent sameNameExpect : Bool) :
    shouldDiagnose hasSite bundledStdlib actualParent sameNameExpect = true ↔
      hasSite = true ∧ bundledStdlib = false ∧ actualParent = false ∧ sameNameExpect = false := by
  cases hasSite <;> cases bundledStdlib <;> cases actualParent <;> cases sameNameExpect <;>
    decide

end ParserProofs.OrphanActualDiagnostics
