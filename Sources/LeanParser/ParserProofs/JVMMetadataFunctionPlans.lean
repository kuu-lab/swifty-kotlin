/-! Function signature layout and contract encoding decisions for JVM metadata. -/

namespace ParserProofs.JVMMetadataContract

inductive Effect where
  | normalReturn (parameterReference : Nat)
  | callsInPlace (parameterReference invocation : Nat)
  deriving DecidableEq, Repr

def invocation : Nat → Option Nat
  | 1 => some 0
  | 2 => some 1
  | 3 => some 2
  | _ => none

def normalReturn (parameterCount condition : Nat) : Option Effect :=
  if condition < parameterCount then some (.normalReturn (condition + 1)) else none

def plan (parameterCount condition : Nat) (calls : List (Nat × Nat)) : List Effect :=
  (normalReturn parameterCount condition).toList ++
    (calls.mergeSort (fun a b => a.1 ≤ b.1)).filterMap fun (parameter, kind) =>
      (invocation kind).map fun invocationKind => .callsInPlace (parameter + 1) invocationKind

theorem normalReturn_outOfRange (parameterCount condition : Nat)
    (h : parameterCount ≤ condition) : normalReturn parameterCount condition = none := by
  simp [normalReturn, Nat.not_lt.mpr h]

theorem noEffects : plan 1 1 [(0, 0)] = [] := by decide +kernel

theorem effectsInMetadataOrder :
    plan 5 2 [(4, 3), (1, 2), (0, 0), (3, 1)] =
      [.normalReturn 3, .callsInPlace 2 1, .callsInPlace 4 0, .callsInPlace 5 2] := by
  have sorted : ([(4, 3), (1, 2), (0, 0), (3, 1)] : List (Nat × Nat)).mergeSort
      (fun a b => a.1 ≤ b.1) = [(0, 0), (1, 2), (3, 1), (4, 3)] := by
    simp [List.mergeSort]
  unfold plan
  rw [sorted]
  decide +kernel

end ParserProofs.JVMMetadataContract

namespace ParserProofs.JVMMetadataFunctionLayout

inductive ArgumentGroup where
  | context
  | receiver
  | values
  | result
  | continuation
  | nullableAny
  deriving DecidableEq

def ArgumentGroup.code : ArgumentGroup → UInt64
  | .context => 0
  | .receiver => 1
  | .values => 2
  | .result => 3
  | .continuation => 4
  | .nullableAny => 5

def ArgumentGroup.size (contextCount valueCount : Nat) : ArgumentGroup → Nat
  | .context => contextCount
  | .values => valueCount
  | _ => 1

def argumentGroups (hasReceiver isSuspend : Bool) : List ArgumentGroup :=
  [.context] ++ (if hasReceiver then [.receiver] else []) ++ [.values] ++
    (if isSuspend then [.continuation, .nullableAny] else [.result])

def arity (contextCount valueCount : Nat) (hasReceiver isSuspend : Bool) : Nat :=
  contextCount + valueCount + (if hasReceiver then 1 else 0) + (if isSuspend then 1 else 0)

def flags (isSuspend : Bool) : UInt64 := if isSuspend then 1 else 0

theorem argumentCount (contextCount valueCount : Nat) (hasReceiver isSuspend : Bool) :
    ((argumentGroups hasReceiver isSuspend).map (ArgumentGroup.size contextCount valueCount)).sum =
      arity contextCount valueCount hasReceiver isSuspend + 1 := by
  cases hasReceiver <;> cases isSuspend <;>
    simp [argumentGroups, ArgumentGroup.size, arity] <;> omega

theorem suspendSuffix (hasReceiver : Bool) :
    (argumentGroups hasReceiver true).dropLast.getLast? = some .continuation ∧
      (argumentGroups hasReceiver true).getLast? = some .nullableAny := by
  cases hasReceiver <;> decide

theorem ordinarySuffix (hasReceiver : Bool) :
    (argumentGroups hasReceiver false).getLast? = some .result := by
  cases hasReceiver <;> decide

end ParserProofs.JVMMetadataFunctionLayout
