import Std.Data.HashSet.Lemmas

namespace ParserProofs.CallsInPlacePromotion

inductive InvocationKind where
  | unknown
  | atMostOnce
  | atLeastOnce
  | exactlyOnce

def InvocationKind.guaranteesInvocation : InvocationKind → Bool
  | .unknown | .atMostOnce => false
  | .atLeastOnce | .exactlyOnce => true

structure Effect where
  parameterSymbol : UInt64
  kind : InvocationKind

structure ArgumentBinding where
  argumentIndex : Nat
  parameterIndex : Nat

structure Call where
  isSafe : Bool
  parameterSymbols : List UInt64
  argumentBindings : List ArgumentBinding
  effects : List Effect
  initializedByArgument : Array (List UInt64)

def Effect.initializedSymbols (effect : Effect) (call : Call) : List UInt64 :=
  if effect.kind.guaranteesInvocation then
    (do
      let parameterIndex ← call.parameterSymbols.findIdx? (· == effect.parameterSymbol)
      let binding ← call.argumentBindings.find? (fun (binding : ArgumentBinding) => binding.parameterIndex == parameterIndex)
      call.initializedByArgument[binding.argumentIndex]?).getD []
  else
    []

def candidates (call : Call) : List UInt64 :=
  if call.isSafe then []
  else (Std.HashSet.ofList (call.effects.flatMap (·.initializedSymbols call))).toList

theorem safeCallHasNoCandidates (call : Call) (safe : call.isSafe = true) :
    candidates call = [] := by
  simp [candidates, safe]

theorem memCandidates {call : Call} {symbol : UInt64} :
    symbol ∈ candidates call ↔
      call.isSafe = false ∧ ∃ effect ∈ call.effects, symbol ∈ effect.initializedSymbols call := by
  cases safe : call.isSafe <;>
    simp [candidates, safe, Std.HashSet.mem_iff_contains,
      Std.HashSet.contains_ofList, List.contains_iff_mem]

theorem candidatesNodup (call : Call) : (candidates call).Nodup := by
  unfold candidates
  split
  · exact List.nodup_nil
  · simpa [List.Nodup] using
      (Std.HashSet.distinct_toList
        (m := Std.HashSet.ofList (call.effects.flatMap (·.initializedSymbols call))))

end ParserProofs.CallsInPlacePromotion
