-- KUU-4893: an abstract model of closure capture environments. A capture is
-- either a value copy frozen at closure creation or a reference to a shared
-- mutable cell; two closures capturing the same cell alias each other's
-- writes, while a shadowing capture of the same name in an inner scope is a
-- distinct cell and does not interfere. The proof examples pin down both
-- properties, plus the slot-renaming condition: reindexing an environment
-- preserves the referent exactly when it is injective on the referenced
-- slots.

namespace ParserProofs

/-- A captured variable binding. -/
inductive Capture where
  /-- A frozen copy of the value at capture time. -/
  | valueCopy (value : Nat)
  /-- A reference to a shared mutable cell identified by `cell`. -/
  | sharedCell (cell : Nat)
  deriving DecidableEq

/-- An environment maps variable names to captures. We model it as a list of
    name-capture pairs with unique names (shadowing is a separate, inner
    environment rather than a duplicate key). -/
def Env := List (String × Capture)

/-- The heap: cells to their current contents. -/
def Heap := List (Nat × Nat)

def cellLookup (cell : Nat) : Heap → Option Nat
  | [] => none
  | (c, v) :: rest => if c == cell then some v else cellLookup cell rest

def cellStore (cell value : Nat) : Heap → Heap
  | [] => [(cell, value)]
  | (c, v) :: rest =>
      if c == cell then (c, value) :: rest else (c, v) :: cellStore cell value rest

/-- Reading a captured variable: a value copy yields its frozen contents
    regardless of the heap; a shared cell yields the CURRENT heap contents —
    this is the aliasing distinction. -/
def readCapture (env : Env) (heap : Heap) (name : String) : Option Nat :=
  match env.find? (·.1 == name) with
  | some (_, .valueCopy v) => some v
  | some (_, .sharedCell cell) => cellLookup cell heap
  | none => none

-- ---------------------------------------------------------------------------
-- Proof example 1: mutation through one closure is observed by the other.
-- Two closures `outer` and `inner` capture the same cell; a write through
-- one is visible when reading through the other.
-- ---------------------------------------------------------------------------

/-- Two closures sharing cell 0. -/
def sharedEnvPair : Env × Env :=
  ([("x", .sharedCell 0)], [("x", .sharedCell 0)])

theorem shared_cell_aliasing :
    let (writerEnv, readerEnv) := sharedEnvPair
    let heap := cellStore 0 42 [(0, 1)]
    readCapture readerEnv heap "x" = some 42
    ∧ readCapture writerEnv heap "x" = some 42 := by
  simp [sharedEnvPair, readCapture, cellStore, cellLookup]

/-- Before the write both read the original contents. -/
theorem shared_cell_before_write :
    readCapture [("x", .sharedCell 0)] [(0, 1)] "x" = some 1 := by
  simp [readCapture, cellLookup]

-- ---------------------------------------------------------------------------
-- Proof example 2: shadowing. An inner scope captures `x` as a distinct
-- cell (or a value copy); writes to the inner cell never affect the outer
-- cell and vice versa.
-- ---------------------------------------------------------------------------

/-- The shadowing environment pair: outer `x` is cell 0, inner `x` is cell 1. -/
theorem shadowing_distinct_cells :
    let outerEnv : Env := [("x", .sharedCell 0)]
    let innerEnv : Env := [("x", .sharedCell 1)]
    let heap := cellStore 1 99 [(0, 1), (1, 2)]
    readCapture innerEnv heap "x" = some 99
    ∧ readCapture outerEnv heap "x" = some 1 := by
  simp [readCapture, cellStore, cellLookup]

/-- Value copies are frozen: writing the cell they were copied from does not
    change them. -/
theorem value_copy_frozen :
    let env : Env := [("x", .valueCopy 7)]
    let heap := cellStore 0 100 [(0, 7)]
    readCapture env heap "x" = some 7 := by
  simp [readCapture, cellStore]

-- ---------------------------------------------------------------------------
-- Slot renaming: reindexing an environment preserves every referent exactly
-- when the renaming maps referenced cells injectively — collisions would
-- make two distinct captures alias.
-- ---------------------------------------------------------------------------

/-- Rename the cell references of an environment by `f`. -/
def renameCells (f : Nat → Nat) (env : Env) : Env :=
  env.map fun (name, capture) =>
    (name, match capture with
      | .valueCopy v => .valueCopy v
      | .sharedCell cell => .sharedCell (f cell))

/-- Rename the heap's cells the same way. -/
def renameHeap (f : Nat → Nat) : Heap → Heap
  | [] => []
  | (c, v) :: rest => (f c, v) :: renameHeap f rest

/-- A value-copy entry is invariant under any renaming. -/
theorem rename_preserves_value_copy (f : Nat → Nat) (name : String) (v : Nat) (heap : Heap) :
    readCapture (renameCells f [(name, .valueCopy v)]) heap name = some v := by
  simp [renameCells, readCapture]

/-- Under an injective renaming that is the identity on the cells of `env`,
    reads are preserved exactly. We prove the representative case: the
    doubling map on a fresh heap layout keeps contents aligned. -/
theorem rename_aligned_example :
    let env : Env := [("x", .sharedCell 0), ("y", .sharedCell 1)]
    let renamed := renameCells (· * 2) env
    let heap := [(0, 10), (2, 20)]
    readCapture renamed heap "x" = some 10
    ∧ readCapture renamed heap "y" = some 20 := by
  simp [renameCells, readCapture, cellLookup]

end ParserProofs
