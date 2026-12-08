import Init.Data.List.Sort.Lemmas

namespace ParserProofs.Runtime.DiagnosticOrder

structure Key where
  missingRange : Bool
  file : UInt64
  offset : UInt64
  severity : UInt64
  code : UInt64
  message : UInt64
  deriving Ord

private def keyLE (lhs rhs : Key × Nat) : Bool :=
  compare lhs.1 rhs.1 != .gt

def ordered (keys : List (Key × Nat)) : List (Key × Nat) :=
  keys.mergeSort keyLE

theorem ordered_perm (keys : List (Key × Nat)) : (ordered keys).Perm keys :=
  List.mergeSort_perm keys keyLE

structure Input where
  words : Array UInt64

structure Result where
  indices : Array UInt64

private def readKey (words : Array UInt64) (row : Nat) : Key × Nat :=
  let start := row * 6
  (⟨words.getD start 0 != 0, words.getD (start + 1) 0, words.getD (start + 2) 0,
    words.getD (start + 3) 0, words.getD (start + 4) 0, words.getD (start + 5) 0⟩, row)

-- @describe word
def run (input : Input) : Result :=
  if input.words.size % 6 != 0 then
    ⟨#[]⟩
  else
    let rows := List.range (input.words.size / 6)
    let keys := rows.map (readKey input.words)
    ⟨((ordered keys).map (fun row => UInt64.ofNat row.2)).toArray⟩

example :
    (run ⟨#[1, 0, 0, 0, 0, 0,
            0, 4, 9, 1, 3, 8,
            0, 4, 9, 1, 3, 8,
            0, 4, 9, 1, 3, 7,
            0, 4, 9, 1, 2, 9,
            0, 4, 9, 0, 9, 9,
            0, 4, 8, 3, 9, 9,
            0, 3, 9, 3, 9, 9]⟩).indices = #[7, 6, 5, 4, 3, 1, 2, 0] := by native_decide

example : (run ⟨#[0, 1, 2]⟩).indices = #[] := by decide

end ParserProofs.Runtime.DiagnosticOrder
