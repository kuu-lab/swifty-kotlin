set_option warningAsError true

namespace ParserProofs.CallableConflict

structure Declaration where
  isExpect : Bool := false
  isActual : Bool := false
  isSynthetic : Bool := false
  isPrivate : Bool := false
  isTopLevel : Bool := false
  isImported : Bool := false
  isBundledStdlib : Bool := false

inductive Comparison where
  | skip
  | source
  | jvmErased
  deriving DecidableEq, Repr

def expectActualPair (incoming existing : Declaration) : Bool :=
  incoming.isExpect != incoming.isActual &&
  existing.isExpect != existing.isActual &&
  incoming.isExpect != existing.isExpect

def privateAcrossFiles (incoming existing : Declaration) (differentFiles : Bool) : Bool :=
  incoming.isPrivate && existing.isPrivate && incoming.isTopLevel && existing.isTopLevel &&
  differentFiles

def comparison (incoming existing : Declaration)
    (isJVM importedStub differentFiles : Bool) : Comparison :=
  if isJVM && importedStub then .skip
  else if expectActualPair incoming existing ||
      incoming.isSynthetic != existing.isSynthetic ||
      privateAcrossFiles incoming existing differentFiles then .skip
  else if isJVM then .jvmErased
  else if incoming.isImported || existing.isImported ||
      incoming.isBundledStdlib || existing.isBundledStdlib then .skip
  else .source

theorem jvmImportedStubSkips (incoming existing : Declaration) (differentFiles : Bool) :
    comparison incoming existing true true differentFiles = .skip := by
  simp [comparison]

theorem privateAcrossFilesSkips (incoming existing : Declaration)
    (isJVM importedStub differentFiles : Bool)
    (disjoint : privateAcrossFiles incoming existing differentFiles = true) :
    comparison incoming existing isJVM importedStub differentFiles = .skip := by
  simp [comparison, disjoint]

theorem jvmDoesNotUseSourceExemptions (incoming existing : Declaration) (differentFiles : Bool)
    (eligible : (expectActualPair incoming existing ||
      incoming.isSynthetic != existing.isSynthetic ||
      privateAcrossFiles incoming existing differentFiles) = false) :
    comparison incoming existing true false differentFiles = .jvmErased := by
  simp [comparison, eligible]

end ParserProofs.CallableConflict
