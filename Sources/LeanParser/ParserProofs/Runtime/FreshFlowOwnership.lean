import ParserProofs.FreshFlowOwnership

namespace ParserProofs.Runtime.FreshFlowOwnership

open ParserProofs.FreshFlowOwnership

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  functions : Array UInt64

private abbrev Reader := ReaderT (Array UInt64) (StateT Nat Option)

private def word : Reader Nat := do
  let words ← read
  let cursor ← get
  let value ← words[cursor]?
  set (cursor + 1)
  return value.toNat

private def index (limit : Nat) : Reader Nat := do
  let value ← word
  guard (value < limit)
  return value

private def count : Reader Nat := do
  let length ← word
  let words ← read
  let cursor ← get
  guard (length ≤ words.size - cursor)
  return length

private def indices (limit : Nat) : Reader (List Nat) := do
  let count ← count
  let mut values := []
  for _ in [:count] do
    values := (← index limit) :: values
  return values.reverse

-- Each function has a local value count followed by a length-prefixed stream of
-- facts. Call-result facts carry the callee index only for inferred ownership.
private def readFunction (functionCount : Nat) : Reader Function := do
  let valueCount ← word
  let length ← count
  guard (valueCount ≤ length)
  let stop := (← get) + length
  let mut copies := Array.replicate valueCount ([] : List Nat)
  let mut function : Function := { copies := #[] }
  for _ in [:length] do
    if (← get) ≥ stop then break
    match ← word with
    | 0 => function := { function with roots := (← index valueCount) :: function.roots }
    | 1 =>
      let value ← index valueCount
      let callee ← index functionCount
      function := { function with callResults := (value, callee) :: function.callResults }
    | 2 =>
      function := { function with borrowedWrites := (← index valueCount) :: function.borrowedWrites }
    | 3 =>
      let source ← index valueCount
      let target ← index valueCount
      copies := copies.modify source (target :: ·)
    | 4 => function := { function with returns := (← index valueCount) :: function.returns }
    | 5 => function := { function with hasOtherReturn := true }
    | 6 =>
      function := { function with escapingValues := (← index valueCount) :: function.escapingValues }
    | _ => failure
  guard ((← get) = stop)
  return { function with copies }

-- Module layout: function count, declaration order, then a caller list and
-- function record per symbol. Each index list is prefixed by its length.
private def readModule : Reader (List Nat) := do
  let functionCount ← count
  let declarationOrder ← indices functionCount
  let mut callers := Array.mkEmpty functionCount
  let mut functions := Array.mkEmpty functionCount
  for _ in [:functionCount] do
    callers := callers.push (← indices functionCount)
    functions := functions.push (← readFunction functionCount)
  guard ((← get) = (← read).size)
  return infer functions callers declarationOrder

-- @describe word
def run (input : Input) : Result :=
  match (readModule.run input.words).run 0 with
  | some (functions, _) => ⟨1, (functions.map Nat.toUInt64).toArray⟩
  | none => ⟨0, #[]⟩

end ParserProofs.Runtime.FreshFlowOwnership
