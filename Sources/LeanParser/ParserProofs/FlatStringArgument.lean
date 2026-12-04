-- KUU-4920: physical expansion of FlatString arguments at the runtime ABI.
-- Each string aggregate argument occupies four consecutive ABI slots
-- (data pointer, length, byte count, hash) while every other argument keeps
-- a single slot, preserving the relative order of normal arguments.

namespace ParserProofs

inductive FlatStringField where
  | data | length | byteCount | hash
  deriving BEq

def flatStringFields : List FlatStringField :=
  [.data, .length, .byteCount, .hash]

inductive FlatSlot where
  | single (argument : Nat)
  | field (argument field : Nat)
  deriving Repr

def expandFrom : List Bool → Nat → List FlatSlot
  | [], _ => []
  | true :: rest, i =>
    (List.range flatStringFields.length).map (.field i) ++ expandFrom rest (i + 1)
  | false :: rest, i => .single i :: expandFrom rest (i + 1)

/-- The physical argument plan: for each logical argument in order, either
    one pass-through slot or the four aggregate fields in ABI order. -/
def expandArguments (isString : List Bool) : List FlatSlot :=
  expandFrom isString 0

/-- Every block is either a single pass-through slot or the four consecutive
    fields of one aggregate in ABI order 0, 1, 2, 3. -/
def validBlocks : List FlatSlot → Prop
  | [] => True
  | .single _ :: rest => validBlocks rest
  | .field a 0 :: .field b 1 :: .field c 2 :: .field d 3 :: rest =>
    a = b ∧ b = c ∧ c = d ∧ validBlocks rest
  | _ => False

theorem expandFrom_valid_blocks : ∀ (isString : List Bool) (start : Nat),
    validBlocks (expandFrom isString start) := by
  intro isString
  induction isString with
  | nil => intro start; exact True.intro
  | cons head rest ih =>
    intro start
    cases head
    · simp only [expandFrom, validBlocks]
      exact ih (start + 1)
    · simp [expandFrom, flatStringFields, validBlocks]
      exact ⟨rfl, rfl, rfl, ih (start + 1)⟩

theorem expandArguments_valid_blocks (isString : List Bool) :
    validBlocks (expandArguments isString) :=
  expandFrom_valid_blocks isString 0

/-- Normal (non-string) arguments keep their input order. -/
def singleArguments : List FlatSlot → List Nat
  | [] => []
  | .single a :: rest => a :: singleArguments rest
  | .field _ _ :: rest => singleArguments rest

/-- The indices of the normal arguments, in order. -/
def nonStringIndices : List Bool → Nat → List Nat
  | [], _ => []
  | true :: rest, i => nonStringIndices rest (i + 1)
  | false :: rest, i => i :: nonStringIndices rest (i + 1)

/-- Normal (non-string) arguments keep their input order: the pass-through
    slots of the expansion are exactly the non-string positions, ascending. -/
theorem expandFrom_singles : ∀ (isString : List Bool) (start : Nat),
    singleArguments (expandFrom isString start) = nonStringIndices isString start := by
  intro isString
  induction isString with
  | nil => intro start; rfl
  | cons head rest ih =>
    intro start
    cases head
    · show start :: singleArguments (expandFrom rest (start + 1)) = start :: nonStringIndices rest (start + 1)
      exact congrArg (start :: ·) (ih (start + 1))
    · show singleArguments (expandFrom rest (start + 1)) = nonStringIndices rest (start + 1)
      exact ih (start + 1)

end ParserProofs
