import Std

namespace ParserProofs.Runtime.LSPCodeActionSourceRoute

inductive SourceCodeActionRoute where
  | none
  | explicitEdits
  | insertOverride
  | removeConst
  deriving DecidableEq

def select (hasExplicitEdits : Bool) (diagnosticCode : String) : SourceCodeActionRoute :=
  if hasExplicitEdits then .explicitEdits
  else if diagnosticCode == "KSWIFTK-SEMA-OVERRIDE" then .insertOverride
  else if diagnosticCode == "KSWIFTK-SEMA-0080" then .removeConst
  else .none

structure Input where
  code : ByteArray
  hasExplicitEdits : Bool

structure Result where
  route : SourceCodeActionRoute

-- @describe word
def run (input : Input) : Result :=
  ⟨select input.hasExplicitEdits ((String.fromUTF8? input.code).getD "")⟩

end ParserProofs.Runtime.LSPCodeActionSourceRoute
