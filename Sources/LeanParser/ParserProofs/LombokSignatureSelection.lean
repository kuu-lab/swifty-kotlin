import Std

namespace ParserProofs.LombokSignatureSelection

inductive Kind where
  | other | constructor | function | class | enumClass
  deriving DecidableEq

def Kind.fromCode : UInt64 → Kind
  | 1 => .constructor
  | 2 => .function
  | 3 => .class
  | 4 => .enumClass
  | _ => .other

structure Callable where
  kind : Kind
  owner : Option UInt64
  arity : Option UInt64

def matchesSignature (kind : Kind) (owner arity : UInt64) (candidate : Callable) : Bool :=
  decide (candidate.kind = kind) && candidate.owner == some owner && candidate.arity == some arity

def firstMatchingCallable (kind : Kind) (owner arity : UInt64) (candidates : List Callable) :
    Option Nat :=
  candidates.findIdx? (matchesSignature kind owner arity)

def isSuperclass (kind : Kind) : Bool :=
  decide (kind = .class ∨ kind = .enumClass)

def firstSuperclass (kinds : List Kind) : Option Nat :=
  kinds.findIdx? isSuperclass

theorem matchingCallableAbsent (kind : Kind) (owner arity : UInt64) (candidates : List Callable) :
    firstMatchingCallable kind owner arity candidates = none ↔
      ∀ candidate ∈ candidates,
        ¬ (candidate.kind = kind ∧ candidate.owner = some owner ∧ candidate.arity = some arity) := by
  simp [firstMatchingCallable, List.findIdx?_eq_none_iff, matchesSignature, and_assoc]

theorem matchingCallableFirst (kind : Kind) (owner arity : UInt64) (rest : List Callable) :
    firstMatchingCallable kind owner arity (⟨kind, some owner, some arity⟩ :: rest) = some 0 := by
  simp [firstMatchingCallable, List.findIdx?_cons, matchesSignature]

theorem superclassFirst (kind : Kind) (rest : List Kind) (eligible : isSuperclass kind = true) :
    firstSuperclass (kind :: rest) = some 0 := by
  simp [firstSuperclass, List.findIdx?_cons, eligible]

theorem superclassSkipsOther (kind : Kind) (rest : List Kind) (ineligible : isSuperclass kind = false) :
    firstSuperclass (kind :: rest) = (firstSuperclass rest).map (· + 1) := by
  simp [firstSuperclass, List.findIdx?_cons, ineligible]

end ParserProofs.LombokSignatureSelection
