import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

inductive BalancedDelimiterResult where
  | missingOpen (index : Nat)
  | matched (index : Nat)
  | exhausted (index : Nat)
  deriving DecidableEq

def balancedDelimiterTail (input : Input) (opening closing : Kind) (index depth : Nat) :
    Nat → BalancedDelimiterResult
  | 0 => .exhausted index
  | fuel + 1 =>
    let kind := (input.get index).kind
    if kind == opening then balancedDelimiterTail input opening closing (index + 1) (depth + 1) fuel
    else if kind == closing then
      if depth == 1 then .matched index
      else balancedDelimiterTail input opening closing (index + 1) (depth - 1) fuel
    else balancedDelimiterTail input opening closing (index + 1) depth fuel

def scanBalancedDelimiter (input : Input) (start : Nat) (opening closing : Kind) :
    BalancedDelimiterResult :=
  if (input.get start).kind != opening then .missingOpen start
  else balancedDelimiterTail input opening closing start 0 (input.count - start)

theorem balancedDelimiterRejectsMissingOpen
    (missing : (input.get start).kind ≠ opening) :
    scanBalancedDelimiter input start opening closing = .missingOpen start := by
  simp [scanBalancedDelimiter, missing]

theorem balancedDelimiterAdvancesOpening
    (openToken : (input.get index).kind = opening) :
    balancedDelimiterTail input opening closing index depth (fuel + 1) =
      balancedDelimiterTail input opening closing (index + 1) (depth + 1) fuel := by
  simp [balancedDelimiterTail, openToken]

theorem balancedDelimiterAdvancesNestedClose
    (closeToken : (input.get index).kind = closing)
    (notOpening : (input.get index).kind ≠ opening)
    (nested : 1 < depth) :
    balancedDelimiterTail input opening closing index depth (fuel + 1) =
      balancedDelimiterTail input opening closing (index + 1) (depth - 1) fuel := by
  have different : closing ≠ opening := by
    intro same
    apply notOpening
    rw [closeToken, same]
  simp [balancedDelimiterTail, closeToken, notOpening, different, Nat.ne_of_gt nested]

theorem balancedDelimiterStopsAtOuterClose
    (closeToken : (input.get index).kind = closing)
    (notOpening : (input.get index).kind ≠ opening) :
    balancedDelimiterTail input opening closing index 1 (fuel + 1) = .matched index := by
  have different : closing ≠ opening := by
    intro same
    apply notOpening
    rw [closeToken, same]
  simp [balancedDelimiterTail, closeToken, notOpening, different]

theorem balancedDelimiterAdvancesOther
    (notOpening : (input.get index).kind ≠ opening)
    (notClosing : (input.get index).kind ≠ closing) :
    balancedDelimiterTail input opening closing index depth (fuel + 1) =
      balancedDelimiterTail input opening closing (index + 1) depth fuel := by
  simp [balancedDelimiterTail, notOpening, notClosing]

theorem balancedDelimiterStopsAtFuelBoundary :
    balancedDelimiterTail input opening closing index depth 0 = .exhausted index := rfl

theorem balancedDelimiterConsumesThroughClose
    (openToken : (input.get start).kind = opening)
    (closeToken : (input.get (start + 1)).kind = closing)
    (notOpening : (input.get (start + 1)).kind ≠ opening)
    (enough : 2 ≤ input.count - start) :
    scanBalancedDelimiter input start opening closing = .matched (start + 1) := by
  have different : closing ≠ opening := by
    intro same
    apply notOpening
    rw [closeToken, same]
  cases countEq : input.count - start with
  | zero => omega
  | succ remaining =>
    cases remaining with
    | zero => omega
    | succ rest =>
      simp [scanBalancedDelimiter, openToken, balancedDelimiterTail, closeToken, notOpening, different, countEq]

@[export kswiftk_lean_balanced_delimiter]
def scanBalancedDelimiterFrom (context count start : USize) (opening closing : UInt8) : IO UInt64 := do
  let input := callbackInput context count
  let result := scanBalancedDelimiter input start.toNat (decodeKind opening) (decodeKind closing)
  let encoded := match result with
    | .missingOpen _ => 0
    | .matched index => index * 4 + 1
    | .exhausted index => index * 4 + 2
  return encoded.toUInt64

end TypeArguments.FFI
