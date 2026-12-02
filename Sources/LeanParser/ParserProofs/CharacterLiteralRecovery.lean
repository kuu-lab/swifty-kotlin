set_option warningAsError true

namespace CharacterLiteralRecovery

def isLineBreak (byte : UInt8) : Bool := byte == 0x0A || byte == 0x0D

def isSurplus (byte : UInt8) : Bool := byte != 0x27 && !isLineBreak byte

@[specialize]
def scan (read : Nat → UInt8) (offset : Nat) : Nat → Nat × Bool
  | 0 => (offset, false)
  | remaining + 1 =>
    let byte := read offset
    if byte == 0x27 then (offset + 1, true)
    else if isLineBreak byte then (offset, false)
    else scan read (offset + 1) remaining

theorem scanSkipsSurplusPrefix (read : Nat → UInt8) (offset width remaining : Nat)
    (surplus : ∀ i, i < width → isSurplus (read (offset + i)) = true) :
    scan read offset (width + remaining) = scan read (offset + width) remaining := by
  induction width generalizing offset with
  | zero => simp
  | succ width ih =>
    have first := surplus 0 (by omega)
    simp [isSurplus, bne] at first
    have rest (i : Nat) (within : i < width) : isSurplus (read (offset + 1 + i)) = true := by
      rw [show offset + 1 + i = offset + (i + 1) from by omega]
      exact surplus (i + 1) (by omega)
    rw [show width + 1 + remaining = width + remaining + 1 from by omega]
    rw [show offset + (width + 1) = offset + 1 + width from by omega]
    simpa [scan, first.1, first.2] using ih (offset + 1) rest

theorem scanConsumesFirstQuote (read : Nat → UInt8) (offset width remaining : Nat)
    (surplus : ∀ i, i < width → isSurplus (read (offset + i)) = true)
    (quote : read (offset + width) = 0x27) :
    scan read offset (width + (remaining + 1)) = (offset + width + 1, true) := by
  rw [scanSkipsSurplusPrefix read offset width (remaining + 1) surplus]
  simp [scan, quote]

theorem scanLeavesFirstLineBreak (read : Nat → UInt8) (offset width remaining : Nat)
    (surplus : ∀ i, i < width → isSurplus (read (offset + i)) = true)
    (lineBreak : isLineBreak (read (offset + width)) = true) :
    scan read offset (width + (remaining + 1)) = (offset + width, false) := by
  have notQuote : (read (offset + width) == 0x27) = false := by
    cases quote : (read (offset + width) == 0x27)
    · rfl
    · have byte : read (offset + width) = 0x27 := by simpa using quote
      rw [byte] at lineBreak
      contradiction
  rw [scanSkipsSurplusPrefix read offset width (remaining + 1) surplus]
  simp [scan, notQuote, lineBreak]

theorem scanStopsAtEOF (read : Nat → UInt8) (offset width : Nat)
    (surplus : ∀ i, i < width → isSurplus (read (offset + i)) = true) :
    scan read offset width = (offset + width, false) := by
  simpa [scan] using scanSkipsSurplusPrefix read offset width 0 surplus

theorem scanCursorInBounds (read : Nat → UInt8) (offset remaining : Nat) :
    offset ≤ (scan read offset remaining).1 ∧ (scan read offset remaining).1 ≤ offset + remaining := by
  induction remaining generalizing offset with
  | zero => simp [scan]
  | succ remaining ih =>
    simp only [scan]
    split
    · simp
    · split
      · simp
      · have bounds := ih (offset + 1)
        omega

end CharacterLiteralRecovery
