import ParserProofs.FrontendOperators

set_option warningAsError true

section

/- Original module: IndexedCompoundOperation. -/

namespace ParserProofs.Runtime.IndexedCompoundOperation

open ParserProofs.BinaryOperators
open ParserProofs.IndexedCompoundOperation

structure Input where
  operation : UInt8
  elementKind : OperandKind
  valueKind : OperandKind
  resultKind : OperandKind
  wrapResult : Bool

-- @describe scalar ParserProofs.Runtime.IndexedCompoundOperation.run
def run (input : Input) : Plan :=
  if input.operation > 5 then { callee := 0 }
  else
    match binaryOperator (inputFromCode input.operation.toNat) .none with
    | some op => plan op input.elementKind input.valueKind input.resultKind input.wrapResult
    | none => { callee := 0 }

end ParserProofs.Runtime.IndexedCompoundOperation

end

section

/- Original module: PrefixUnaryDispatch. -/

/-
Record-shaped prefix unary dispatch for the generated word binding.
-/

namespace ParserProofs.Runtime.PrefixUnaryDispatch

open ParserProofs

structure Input where
  current : UInt64
  next : UInt64

structure Result where
  action : UInt64

-- @describe word ParserProofs.Runtime.PrefixUnaryDispatch.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (puDispatch input.current.toNat input.next.toNat)⟩

end ParserProofs.Runtime.PrefixUnaryDispatch

end
