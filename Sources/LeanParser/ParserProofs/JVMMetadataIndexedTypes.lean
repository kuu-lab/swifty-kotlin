namespace JVMMetadataIndexedTypes

inductive Reference where
  | inline (id : Nat)
  | indexed (id : Nat)
  deriving DecidableEq

structure Shape (Payload : Type) where
  payload : Payload
  explicitlyNullable : Bool
  children : List Reference

def maxDepth : Nat := 64

def enter (tableSize firstNullable : Nat) (path : List Nat) :
    Reference → Option (Bool × List Nat)
  | .inline _ => some (false, path)
  | .indexed index =>
    if index < tableSize ∧ index ∉ path then
      some (decide (firstNullable ≤ index), index :: path)
    else none

def expand [Monad m] (load : Reference → OptionT m (Shape Payload))
    (build : Payload → Bool → List Result → OptionT m Result)
    (tableSize firstNullable : Nat) :
    Nat → List Nat → Reference → OptionT m Result
  | 0, _, _ => failure
  | fuel + 1, path, reference => do
    let some (inheritedNullable, path) := enter tableSize firstNullable path reference
      | failure
    let node ← load reference
    let children ← node.children.mapM (expand load build tableSize firstNullable fuel path)
    build node.payload (node.explicitlyNullable || inheritedNullable) children

theorem rejectsExhaustedDepth [Monad m] (load : Reference → OptionT m (Shape Payload))
    (build : Payload → Bool → List Result → OptionT m Result) :
    expand load build tableSize firstNullable 0 path reference = failure := rfl

theorem rejectsCycle [Monad m] (load : Reference → OptionT m (Shape Payload))
    (build : Payload → Bool → List Result → OptionT m Result)
    (ancestor : index ∈ path) :
    expand load build tableSize firstNullable (fuel + 1) path (.indexed index) = failure := by
  simp [expand, enter, ancestor]

theorem rejectsOutOfBounds [Monad m] (load : Reference → OptionT m (Shape Payload))
    (build : Payload → Bool → List Result → OptionT m Result)
    (invalid : tableSize ≤ index) :
    expand load build tableSize firstNullable (fuel + 1) path (.indexed index) = failure := by
  simp [expand, enter, Nat.not_lt_of_ge invalid]

inductive Expanded (Payload : Type) where
  | node (payload : Payload) (nullable : Bool) (children : List (Expanded Payload))

def resolve (load : Reference → Option (Shape Payload)) (tableSize firstNullable : Nat)
    (fuel : Nat) (path : List Nat) (reference : Reference) : Option (Expanded Payload) :=
  (expand (m := Id) (fun ref => (load ref : OptionT Id (Shape Payload)))
    (fun payload nullable children => pure (.node payload nullable children))
    tableSize firstNullable fuel path reference).run

theorem expansionPreservesShape {Payload : Type} {load : Reference → Option (Shape Payload)}
    {shape : Shape Payload}
    (permitted : enter tableSize firstNullable path reference = some (inheritedNullable, nextPath))
    (loaded : load reference = some shape) :
    resolve load tableSize firstNullable (fuel + 1) path reference =
      ((shape.children.mapM (m := OptionT Id) (resolve load tableSize firstNullable fuel nextPath)).run).map
        (Expanded.node shape.payload (shape.explicitlyNullable || inheritedNullable)) := by
  simp only [resolve, expand, permitted]
  change (do
    let node ← (load reference : OptionT Id (Shape Payload))
    let children ← node.children.mapM _
    pure (Expanded.node node.payload (node.explicitlyNullable || inheritedNullable) children)
    : OptionT Id (Expanded Payload)).run = _
  rw [loaded]
  simp only [bind, OptionT.bind, OptionT.mk, OptionT.run, Id.run, pure, OptionT.pure]
  rfl

theorem indexedExpansionPreservesShape
    (inBounds : index < tableSize) (fresh : index ∉ path)
    (loaded : load (.indexed index) = some shape) :
    resolve load tableSize firstNullable (fuel + 1) path (.indexed index) =
      ((shape.children.mapM (m := OptionT Id) (resolve load tableSize firstNullable fuel (index :: path))).run).map
        (Expanded.node shape.payload (shape.explicitlyNullable || decide (firstNullable ≤ index))) :=
  expansionPreservesShape (by simp [enter, inBounds, fresh]) loaded

end JVMMetadataIndexedTypes
