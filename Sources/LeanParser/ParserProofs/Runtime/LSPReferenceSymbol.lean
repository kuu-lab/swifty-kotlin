namespace ParserProofs.Runtime.LSPReferenceSymbol

inductive BindingSource where
  | none
  | identifier
  | call
  | callableTarget
  | callableValue
  deriving DecidableEq

def select (identifier call callableTarget callableValue : Bool) : BindingSource :=
  if identifier then .identifier
  else if call then .call
  else if callableTarget then .callableTarget
  else if callableValue then .callableValue
  else .none

theorem identifierWins (call callableTarget callableValue : Bool) :
    select true call callableTarget callableValue = .identifier := rfl

theorem callWins (callableTarget callableValue : Bool) :
    select false true callableTarget callableValue = .call := rfl

theorem callableTargetWins (callableValue : Bool) :
    select false false true callableValue = .callableTarget := rfl

theorem callableValueWins :
    select false false false true = .callableValue := rfl

theorem unresolved :
    select false false false false = .none := rfl

@[export kswiftk_lean_lsp_reference_symbol_compute]
def compute (identifier call callableTarget callableValue : UInt8) : UInt8 :=
  match select (identifier != 0) (call != 0) (callableTarget != 0) (callableValue != 0) with
  | .none => 0
  | .identifier => 1
  | .call => 2
  | .callableTarget => 3
  | .callableValue => 4

end ParserProofs.Runtime.LSPReferenceSymbol
