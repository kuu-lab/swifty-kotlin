import Std

namespace ParserProofs.JVMConstantPoolScan

inductive Shape where
  | utf8
  | fixed (payloadBytes : Nat) (wide : Bool)
  deriving DecidableEq

def shape (tag : UInt8) : Option Shape :=
  match tag with
  | 1 => some .utf8
  | 3 | 4 | 9 | 10 | 11 | 12 | 17 | 18 => some (.fixed 4 false)
  | 5 | 6 => some (.fixed 8 true)
  | 7 | 8 | 16 | 19 | 20 => some (.fixed 2 false)
  | 15 => some (.fixed 3 false)
  | _ => none

private def jvmsShapes : List (UInt8 × Shape) :=
  [(1, .utf8), (3, .fixed 4 false), (4, .fixed 4 false), (5, .fixed 8 true),
   (6, .fixed 8 true), (7, .fixed 2 false), (8, .fixed 2 false), (9, .fixed 4 false),
   (10, .fixed 4 false), (11, .fixed 4 false), (12, .fixed 4 false), (15, .fixed 3 false),
   (16, .fixed 2 false), (17, .fixed 4 false), (18, .fixed 4 false), (19, .fixed 2 false),
   (20, .fixed 2 false)]

set_option maxRecDepth 4096 in
theorem shape_matches_jvms (tag : UInt8) :
    shape tag = (jvmsShapes.lookup tag) := by
  have allTags : ∀ i : Fin 256, shape i.val.toUInt8 = jvmsShapes.lookup i.val.toUInt8 := by
    decide
  simpa using allTags tag.toFin

def readU2 (bytes : ByteArray) (offset : Nat) : Option Nat := do
  let high ← bytes[offset]?
  let low ← bytes[offset + 1]?
  return high.toNat * 256 + low.toNat

def readLayout (bytes : ByteArray) (offset : Nat) : Option (Nat × Bool) := do
  let tag ← bytes[offset]?
  match ← shape tag with
  | .utf8 =>
    let length ← readU2 bytes (offset + 1)
    return (3 + length, false)
  | .fixed payloadBytes wide => return (1 + payloadBytes, wide)

def slotWidth (wide : Bool) : Nat := if wide then 2 else 1

def appendEntry (sizes : Array Nat) (length : Nat) (wide : Bool) : Array Nat :=
  let sizes := sizes.push length
  if wide then sizes.push 0 else sizes

def scanEntries (bytes : ByteArray) (offset remaining : Nat) (sizes : Array Nat) :
    Option (Nat × Array Nat) :=
  if remaining = 0 then
    some (offset, sizes)
  else
    match readLayout bytes offset with
    | none => none
    | some (length, wide) =>
      let next := offset + length
      if next ≤ bytes.size ∧ slotWidth wide ≤ remaining then
        scanEntries bytes next (remaining - slotWidth wide) (appendEntry sizes length wide)
      else none
termination_by remaining
decreasing_by
  have : 0 < slotWidth wide := by cases wide <;> decide
  omega

def scan (bytes : ByteArray) (start : Nat) : Option (Nat × Array Nat) := do
  let count ← readU2 bytes start
  if count = 0 then none
  else scanEntries bytes (start + 2) (count - 1) #[]

theorem invalid_tag_rejected (bytes : ByteArray) (offset : Nat) (tag : UInt8)
    (atTag : bytes[offset]? = some tag) (invalid : jvmsShapes.lookup tag = none) :
    readLayout bytes offset = none := by
  simp [readLayout, atTag, shape_matches_jvms, invalid]

theorem utf8_layout (bytes : ByteArray) (offset : Nat)
    (atTag : bytes[offset]? = some 1) :
    readLayout bytes offset = (readU2 bytes (offset + 1)).map (fun n => (3 + n, false)) := by
  cases h : readU2 bytes (offset + 1) <;> simp [readLayout, atTag, shape, h]

theorem fixed_layout (bytes : ByteArray) (offset : Nat) (tag : UInt8) (size : Nat) (wide : Bool)
    (atTag : bytes[offset]? = some tag) (spec : jvmsShapes.lookup tag = some (.fixed size wide)) :
    readLayout bytes offset = some (1 + size, wide) := by
  simp [readLayout, atTag, shape_matches_jvms, spec]

theorem wide_slot_step (index count : Nat) (sizes : Array Nat) (length : Nat)
    (room : slotWidth true ≤ count - index) :
    index + 1 < count ∧ index + slotWidth true = index + 2 ∧
      (appendEntry sizes length true)[sizes.size + 1]? = some 0 := by
  simp [slotWidth] at room
  constructor
  · omega
  · refine ⟨rfl, ?_⟩
    change ((sizes.push length).push 0)[sizes.size + 1]? = some 0
    rw [Array.getElem?_push]
    simp

theorem scanEntries_bounds (bytes : ByteArray) (offset remaining : Nat) (sizes : Array Nat)
    (result : Nat × Array Nat) (startBound : offset ≤ bytes.size)
    (ok : scanEntries bytes offset remaining sizes = some result) :
    offset ≤ result.1 ∧ result.1 ≤ bytes.size ∧ result.2.size = sizes.size + remaining := by
  induction remaining using Nat.strongRecOn generalizing offset sizes with
  | ind remaining ih =>
    rw [scanEntries] at ok
    split at ok
    · rename_i empty
      cases ok
      simp [empty, startBound]
    · split at ok
      · contradiction
      · rename_i length wide layout
        dsimp at ok
        split at ok
        · rename_i fits
          have positive : 0 < slotWidth wide := by cases wide <;> decide
          have smaller : remaining - slotWidth wide < remaining := by omega
          obtain ⟨lower, upper, size⟩ := ih _ smaller _ _ fits.1 ok
          have pushed : (appendEntry sizes length wide).size = sizes.size + slotWidth wide := by
            cases wide <;> simp [appendEntry, slotWidth]
          rw [pushed] at size
          exact ⟨by omega, upper, by have := fits.2; omega⟩
        · contradiction

theorem readU2_bounds (bytes : ByteArray) (offset value : Nat)
    (ok : readU2 bytes offset = some value) :
    offset + 2 ≤ bytes.size ∧ value < 65536 := by
  cases highAt : bytes[offset]? with
  | none => simp [readU2, highAt] at ok
  | some high =>
    cases lowAt : bytes[offset + 1]? with
    | none => simp [readU2, highAt, lowAt] at ok
    | some low =>
      have inBounds : offset + 1 < bytes.size := by
        by_cases h : offset + 1 < bytes.size
        · exact h
        · rw [getElem?_neg bytes (offset + 1) h] at lowAt
          contradiction
      simp [readU2, highAt, lowAt] at ok
      have highBound := high.toNat_lt
      have lowBound := low.toNat_lt
      omega

theorem scan_bounds (bytes : ByteArray) (start : Nat) (result : Nat × Array Nat)
    (ok : scan bytes start = some result) :
    ∃ count, readU2 bytes start = some count ∧ 0 < count ∧ count < 65536 ∧
      result.2.size + 1 = count ∧ start + 2 ≤ result.1 ∧ result.1 ≤ bytes.size := by
  cases header : readU2 bytes start with
  | none => simp [scan, header] at ok
  | some count =>
    simp only [scan, header, Option.bind_some] at ok
    change (if count = 0 then none else scanEntries bytes (start + 2) (count - 1) #[]) = some result at ok
    split at ok
    · contradiction
    · obtain ⟨headerEnd, countBound⟩ := readU2_bounds bytes start count header
      obtain ⟨lower, upper, slots⟩ := scanEntries_bounds bytes (start + 2)
        (count - 1) #[] result headerEnd ok
      simp at slots
      exact ⟨count, rfl, by omega, countBound, by omega, lower, upper⟩

theorem truncated_entry_rejected (bytes : ByteArray) (offset remaining length : Nat)
    (sizes : Array Nat) (wide : Bool) (nonempty : remaining ≠ 0)
    (layout : readLayout bytes offset = some (length, wide)) (truncated : bytes.size < offset + length) :
    scanEntries bytes offset remaining sizes = none := by
  have pastEnd : ¬offset + length ≤ bytes.size := by omega
  rw [scanEntries]
  simp [nonempty, layout, pastEnd]

end ParserProofs.JVMConstantPoolScan
