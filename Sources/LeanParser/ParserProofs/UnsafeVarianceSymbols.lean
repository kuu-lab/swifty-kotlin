import Std.Data.HashSet

namespace ParserProofs.UnsafeVarianceSymbols

inductive Reference where
  | branches (children : List UInt32)
  | annotation (base : UInt32) (isUnsafe : Bool)

inductive ResolvedType where
  | branches (children : List UInt32)
  | parameter (symbol : UInt32) (isCaptured : Bool)

def Reference.step [Monad m] (inspect : UInt32 → α → m α) (state : α) :
    Reference → m (List UInt32 × α)
  | .branches children => pure (children, state)
  | .annotation base isUnsafe => do
    let state ← if isUnsafe then inspect base state else pure state
    return ([base], state)

def ResolvedType.localSymbol [Monad m] (isLocal : UInt32 → m Bool) :
    ResolvedType → m (Option UInt32)
  | .parameter symbol false => do
    return if ← isLocal symbol then some symbol else none
  | _ => pure none

partial def collectResolved (load : UInt32 → IO ResolvedType) (isLocal : UInt32 → IO Bool)
    (pending : List UInt32) (symbols : Std.HashSet UInt32) : IO (Std.HashSet UInt32) := do
  match pending with
  | [] => return symbols
  | type :: rest =>
    match ← load type with
    | .branches children => collectResolved load isLocal (children ++ rest) symbols
    | node@(.parameter _ _) =>
      let symbol ← node.localSymbol isLocal
      let symbols := symbol.elim symbols symbols.insert
      collectResolved load isLocal rest symbols

partial def collectReferences (load : UInt32 → IO Reference)
    (inspect : UInt32 → Std.HashSet UInt32 → IO (Std.HashSet UInt32))
    (pending : List UInt32) (symbols : Std.HashSet UInt32) : IO (Std.HashSet UInt32) := do
  match pending with
  | [] => return symbols
  | ref :: rest =>
    let (children, symbols) ← (← load ref).step inspect symbols
    collectReferences load inspect (children ++ rest) symbols

theorem unrelated_annotation_keeps_its_base (inspect : UInt32 → α → Id α)
    (state : α) (base : UInt32) :
    (Reference.annotation base false).step inspect state = ([base], state) := rfl

theorem unsafe_annotation_inspects_before_continuing (inspect : UInt32 → α → Id α)
    (state : α) (base : UInt32) :
    (Reference.annotation base true).step inspect state = ([base], inspect base state) := rfl

theorem captured_parameter_is_excluded (isLocal : UInt32 → Id Bool) (symbol : UInt32) :
    (ResolvedType.parameter symbol true).localSymbol isLocal = none := rfl

theorem nonlocal_parameter_is_excluded (symbol : UInt32) :
    (ResolvedType.parameter symbol false).localSymbol (m := Id) (fun _ => false) = none := rfl

end ParserProofs.UnsafeVarianceSymbols
