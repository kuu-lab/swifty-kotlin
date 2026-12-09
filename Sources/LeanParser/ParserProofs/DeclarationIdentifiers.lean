import ParserProofs.BacktickedIdentifier

namespace ParserProofs.DeclarationIdentifiers

private def isStart (byte : UInt8) : Bool :=
  (0x41 ≤ byte && byte ≤ 0x5A) || (0x61 ≤ byte && byte ≤ 0x7A) || byte == 0x5F || 0x80 ≤ byte

private def isPart (byte : UInt8) : Bool :=
  isStart byte || (0x30 ≤ byte && byte ≤ 0x39)

private def isQuotedBody (byte : UInt8) : Bool :=
  byte != BacktickedIdentifier.delimiter && byte != 0x0A

@[specialize] private def scanWhile (bytes : ByteArray) (accept : UInt8 → Bool)
    (position : Nat) : Nat → Nat
  | 0 => position
  | remaining + 1 =>
    if accept bytes[position]! then scanWhile bytes accept (position + 1) remaining
    else position

private theorem scanWhileBounds (bytes : ByteArray) (accept : UInt8 → Bool)
    (position remaining : Nat) :
    position ≤ scanWhile bytes accept position remaining ∧
      scanWhile bytes accept position remaining ≤ position + remaining := by
  induction remaining generalizing position with
  | zero => simp [scanWhile]
  | succ remaining ih =>
    simp only [scanWhile]
    split
    · have := ih (position + 1)
      omega
    · omega

private def collect (bytes : ByteArray) (position : Nat) (spans : Array (Nat × Nat)) :
    Array (Nat × Nat) :=
  if position < bytes.size then
    let byte := bytes[position]!
    let next := position + 1
    if byte == BacktickedIdentifier.delimiter then
      let close := scanWhile bytes isQuotedBody next (bytes.size - next)
      if close < bytes.size && bytes[close]! == BacktickedIdentifier.delimiter then
        have := (scanWhileBounds bytes isQuotedBody (position + 1) (bytes.size - (position + 1))).1
        collect bytes (close + 1) (spans.push (next, close))
      else
        collect bytes next spans
    else if isStart byte then
      let close := scanWhile bytes isPart next (bytes.size - next)
      have := (scanWhileBounds bytes isPart (position + 1) (bytes.size - (position + 1))).1
      collect bytes close (spans.push (position, close))
    else
      collect bytes next spans
  else spans
termination_by bytes.size - position
decreasing_by all_goals (simp_wf; omega)

private theorem collectBounds (bytes : ByteArray) (position : Nat) (spans : Array (Nat × Nat))
    (valid : ∀ span ∈ spans, span.1 ≤ span.2 ∧ span.2 ≤ bytes.size) :
    ∀ span ∈ collect bytes position spans, span.1 ≤ span.2 ∧ span.2 ≤ bytes.size := by
  fun_induction collect <;> rw [collect] <;> simp (config := { zetaDelta := true }) only [*, ↓reduceIte, Bool.false_eq_true]
  case case1 =>
    rename_i position spans inBounds byte quoted next close closes lower ih
    apply ih
    intro span member
    rw [Array.mem_push] at member
    rcases member with member | rfl
    · exact valid span member
    · simp only [Bool.and_eq_true, decide_eq_true_eq] at closes
      exact ⟨lower, Nat.le_of_lt closes.1⟩
  case case2 =>
    rename_i ih
    exact ih valid
  case case3 =>
    rename_i position spans inBounds byte next unquoted starts close lower ih
    apply ih
    intro span member
    rw [Array.mem_push] at member
    rcases member with member | rfl
    · exact valid span member
    · have upper := (scanWhileBounds bytes isPart next (bytes.size - next)).2
      dsimp [next] at upper
      change position ≤ close ∧ close ≤ bytes.size
      dsimp only [close, next] at upper ⊢
      omega
  case case4 =>
    rename_i ih
    exact ih valid
  case case5 => exact valid

def scan (bytes : ByteArray) : Array (Nat × Nat) :=
  collect bytes 0 #[]

theorem spanBounds (bytes : ByteArray) (span : Nat × Nat) (member : span ∈ scan bytes) :
    span.1 ≤ span.2 ∧ span.2 ≤ bytes.size :=
  collectBounds bytes 0 #[] (by simp) span member

end ParserProofs.DeclarationIdentifiers
