import Std.Data.HashMap
import Std.Data.HashSet

namespace ParserProofs.TypeAnnotationParameterScope

inductive OwnerKind where
  | other
  | nominal
  | typeAlias
  deriving DecidableEq

structure Owner where
  kind : OwnerKind
  inner : Bool
  localSynthetic : Bool

def Owner.capturesParent (owner : Owner) : Bool :=
  owner.kind == .other || owner.inner || owner.localSynthetic

inductive ParameterSource where
  | nominal
  | typeAlias
  | signature
  deriving DecidableEq

def Owner.sources (owner : Owner) : List ParameterSource :=
  if owner.kind == .typeAlias then [.nominal, .typeAlias, .signature] else [.nominal, .signature]

abbrev Bindings := Std.HashMap UInt32 UInt32

def bind (bindings : Bindings) (name symbol : UInt32) : Bindings :=
  bindings.insert name symbol

structure Metadata (m : Type → Type) where
  owner : UInt32 → m Owner
  parent : UInt32 → m (Option UInt32)
  parameters : UInt32 → ParameterSource → Bindings → m Bindings

def collect [Monad m] (metadata : Metadata m) (first : UInt32) : m (Option Bindings) := do
  let mut current := first
  let mut visited : Std.HashSet UInt32 := {}
  let mut bindings : Bindings := {}
  for _ in [:UInt32.size] do
    if visited.contains current then return none
    visited := visited.insert current
    let owner ← metadata.owner current
    for source in owner.sources do
      bindings ← metadata.parameters current source bindings
    if !owner.capturesParent then return some bindings
    match ← metadata.parent current with
    | none => return some bindings
    | some parent => current := parent
  return none

theorem staticNominalStops : (Owner.mk .nominal false false).capturesParent = false := rfl
theorem staticAliasStops : (Owner.mk .typeAlias false false).capturesParent = false := rfl
theorem innerNominalCaptures (localSynthetic : Bool) :
    (Owner.mk .nominal true localSynthetic).capturesParent = true := rfl
theorem localSyntheticCaptures (kind : OwnerKind) (inner : Bool) :
    (Owner.mk kind inner true).capturesParent = true := by cases kind <;> cases inner <;> rfl

theorem laterBindingWins (bindings : Bindings) (name symbol : UInt32) :
    (bind bindings name symbol)[name]? = some symbol := by
  simp [bind]

end ParserProofs.TypeAnnotationParameterScope
