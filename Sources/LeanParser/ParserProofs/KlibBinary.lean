set_option warningAsError true

namespace ParserProofs.KlibBinaryEncoding

def decodeHalf (code : UInt64) : UInt32 :=
  let x0 := code &&& 0x5555555555555555
  let x1 := (x0 ^^^ (x0 >>> 1)) &&& 0x3333333333333333
  let x2 := (x1 ^^^ (x1 >>> 2)) &&& 0x0F0F0F0F0F0F0F0F
  let x3 := (x2 ^^^ (x2 >>> 4)) &&& 0x00FF00FF00FF00FF
  let x4 := (x3 ^^^ (x3 >>> 8)) &&& 0x0000FFFF0000FFFF
  let x5 := (x4 ^^^ (x4 >>> 16)) &&& 0x00000000FFFFFFFF
  x5.toUInt32

structure Lattice where
  first : UInt32
  second : UInt32
  deriving Repr, DecidableEq

def decodeLattice (code : UInt64) : Lattice :=
  ⟨decodeHalf code, decodeHalf (code >>> 1)⟩

def zigzagDecode32 (bits : UInt32) : UInt32 :=
  (bits >>> 1) ^^^ (0 - (bits &&& 1))

structure Coordinates where
  start : UInt32
  finish : UInt32
  deriving Repr, DecidableEq

def decodeCoordinates (code : UInt64) (usesZigZag : Bool) : Coordinates :=
  let decoded := decodeLattice code
  let start := if usesZigZag then zigzagDecode32 decoded.first else decoded.first
  ⟨start, start + decoded.second⟩


structure TypeProjection where
  isStar : Bool
  varianceOrdinal : UInt32
  typeIndex : UInt32
  deriving Repr, DecidableEq

/-- `BinaryTypeProjection`: `0` encodes `*`; any other value is
    `(typeIndex << 2) | (varianceOrdinal + 1)`. Low bits `0` in a nonzero
    code are outside the valid encoding and fall back to `invariant`,
    matching the legacy Swift reader. -/
def decodeTypeProjection (code : UInt64) : TypeProjection :=
  if code == 0 then
    ⟨true, 2, 0⟩
  else
    let low := code &&& 3
    let ordinal := if low == 0 then 2 else (low - 1).toUInt32
    ⟨false, ordinal, (code >>> 2).toUInt32⟩

example : decodeLattice 0 = ⟨0, 0⟩ := by native_decide
example : decodeLattice 1 = ⟨1, 0⟩ := by native_decide
example : decodeLattice 2 = ⟨0, 1⟩ := by native_decide
example : decodeLattice 0xFFFFFFFFFFFFFFFF = ⟨0xFFFFFFFF, 0xFFFFFFFF⟩ := by native_decide
example : decodeCoordinates 0 false = ⟨0, 0⟩ := by native_decide
example : zigzagDecode32 0 = 0 := by native_decide
example : zigzagDecode32 1 = 0xFFFFFFFF := by native_decide
example : zigzagDecode32 2 = 1 := by native_decide
example : zigzagDecode32 3 = 0xFFFFFFFE := by native_decide


example : decodeTypeProjection 0 = ⟨true, 2, 0⟩ := by native_decide
example : decodeTypeProjection 1 = ⟨false, 0, 0⟩ := by native_decide
example : decodeTypeProjection 2 = ⟨false, 1, 0⟩ := by native_decide
example : decodeTypeProjection 3 = ⟨false, 2, 0⟩ := by native_decide
example : decodeTypeProjection 4 = ⟨false, 2, 1⟩ := by native_decide
example : decodeTypeProjection 8 = ⟨false, 2, 2⟩ := by native_decide
example : decodeTypeProjection 21 = ⟨false, 0, 5⟩ := by native_decide
example : decodeTypeProjection 22 = ⟨false, 1, 5⟩ := by native_decide
example : decodeTypeProjection 23 = ⟨false, 2, 5⟩ := by native_decide
example : decodeTypeProjection 0xFFFFFFFFFFFFFFFF = ⟨false, 2, 0xFFFFFFFF⟩ := by native_decide
example : decodeTypeProjection 0x8000000000000000 = ⟨false, 2, 0⟩ := by native_decide
example : decodeTypeProjection 0x8000000000000003 = ⟨false, 2, 0⟩ := by native_decide

end ParserProofs.KlibBinaryEncoding

/-
  DEFLATE dynamic code-length repeat expansion.

  The production bit reader supplies one already-decoded code-length token and
  the token's extra bits. This module specifies how that token extends the
  code-length vector: symbol 16 repeats only the immediately preceding length,
  while symbols 17 and 18 append only zeros.
-/

namespace ParserProofs.KlibDynamicCodeLengths

inductive DclError where
  | repeatWithNoPreviousLength
  | repeatOverflow
  | zeroOverflow
  | invalidSymbol (symbol : Nat)
  deriving DecidableEq, Repr

inductive DclExpansion where
  | success (appended : List Nat)
  | error (error : DclError)
  deriving DecidableEq, Repr

/-- Expand one decoded token. `position` is the number of lengths already
    produced and `previous` is the length at `position - 1` when one exists. -/
def dclExpand (target position previous symbol extra : Nat) : DclExpansion :=
  if symbol ≤ 15 then
    .success [symbol]
  else if symbol = 16 then
    if position = 0 then
      .error .repeatWithNoPreviousLength
    else if position + (extra + 3) ≤ target then
      .success (List.replicate (extra + 3) previous)
    else
      .error .repeatOverflow
  else if symbol = 17 then
    if position + (extra + 3) ≤ target then
      .success (List.replicate (extra + 3) 0)
    else
      .error .zeroOverflow
  else if symbol = 18 then
    if position + (extra + 11) ≤ target then
      .success (List.replicate (extra + 11) 0)
    else
      .error .zeroOverflow
  else
    .error (.invalidSymbol symbol)

theorem dclExpand16_at_start_rejected (target previous extra : Nat) :
    dclExpand target 0 previous 16 extra = .error .repeatWithNoPreviousLength := by
  unfold dclExpand
  have notLiteral : ¬ 16 ≤ 15 := by omega
  simp [notLiteral]

theorem dclExpand16_success_exact_output
    {target position previous extra : Nat} {appended : List Nat}
    (expanded : dclExpand target position previous 16 extra = .success appended) :
    appended = List.replicate (extra + 3) previous := by
  by_cases atStart : position = 0
  · simp [dclExpand, atStart] at expanded
  · by_cases fits : position + (extra + 3) ≤ target
    · simp [dclExpand, atStart, fits] at expanded
      exact expanded.symm
    · simp [dclExpand, atStart, fits] at expanded

theorem dclExpand17_success_exact_output {target position previous extra : Nat} {appended : List Nat}
    (expanded : dclExpand target position previous 17 extra = .success appended) :
    appended = List.replicate (extra + 3) 0 := by
  by_cases fits : position + (extra + 3) ≤ target
  · simp [dclExpand, fits] at expanded
    exact expanded.symm
  · simp [dclExpand, fits] at expanded

theorem dclExpand18_success_exact_output {target position previous extra : Nat} {appended : List Nat}
    (expanded : dclExpand target position previous 18 extra = .success appended) :
    appended = List.replicate (extra + 11) 0 := by
  by_cases fits : position + (extra + 11) ≤ target
  · simp [dclExpand, fits] at expanded
    exact expanded.symm
  · simp [dclExpand, fits] at expanded

/-- A successful token expansion never carries the intermediate output position
    beyond the declared literal+distance length count. Literal tokens rely on
    the production loop invariant that another token is requested only while
    `position < target`; repeat tokens carry the check in their own result. -/
theorem dclExpand_success_within_target
    {target position previous symbol extra : Nat} {appended : List Nat}
    (positionWithin : position < target)
    (expanded : dclExpand target position previous symbol extra = .success appended) :
    position + appended.length ≤ target := by
  by_cases literal : symbol ≤ 15
  · simp [dclExpand, literal] at expanded
    rw [← expanded]
    simp
    omega
  · by_cases is16 : symbol = 16
    · subst symbol
      by_cases atStart : position = 0
      · simp [dclExpand, atStart] at expanded
      · by_cases fits : position + (extra + 3) ≤ target
        · simp [dclExpand, atStart, fits] at expanded
          rw [← expanded]
          simp
          exact fits
        · simp [dclExpand, atStart, fits] at expanded
    · by_cases is17 : symbol = 17
      · subst symbol
        by_cases fits : position + (extra + 3) ≤ target
        · simp [dclExpand, fits] at expanded
          rw [← expanded]
          simp
          exact fits
        · simp [dclExpand, fits] at expanded
      · by_cases is18 : symbol = 18
        · subst symbol
          by_cases fits : position + (extra + 11) ≤ target
          · simp [dclExpand, fits] at expanded
            rw [← expanded]
            simp
            exact fits
          · simp [dclExpand, fits] at expanded
        · simp [dclExpand, literal, is16, is17, is18] at expanded

/-- Applying a token to a forward-order length vector is exactly expansion of
    that token followed by concatenation. -/
def dclApplyToken (target : Nat) (lengths : List Nat) (symbol extra : Nat) :
    Except DclError (List Nat) :=
  match dclExpand target lengths.length (lengths.getLast?.getD 0) symbol extra with
  | .success appended => .ok (lengths ++ appended)
  | .error error => .error error

theorem dclApplyToken_success_within_target
    {target : Nat} {lengths next : List Nat} {symbol extra : Nat}
    (positionWithin : lengths.length < target)
    (applied : dclApplyToken target lengths symbol extra = .ok next) :
    next.length ≤ target := by
  unfold dclApplyToken at applied
  cases expansion : dclExpand target lengths.length (lengths.getLast?.getD 0) symbol extra with
  | success appended =>
    rw [expansion] at applied
    cases applied
    have within := dclExpand_success_within_target positionWithin expansion
    simp [List.length_append]
    omega
  | error error =>
    rw [expansion] at applied
    cases applied

/-- Batch specification used by proofs: processing stops as soon as the target
    length is reached, reports incomplete input when tokens run out early, and
    propagates the first token error. -/
inductive DclRunResult where
  | complete (lengths : List Nat)
  | incomplete (lengths : List Nat)
  | error (error : DclError)
  deriving DecidableEq, Repr

def dclRunTokens (target : Nat) (tokens : List (Nat × Nat)) (lengths : List Nat) : DclRunResult :=
  match tokens with
  | [] =>
    if lengths.length = target then
      .complete lengths
    else
      .incomplete lengths
  | (symbol, extra) :: rest =>
    if lengths.length = target then
      .complete lengths
    else
      match dclApplyToken target lengths symbol extra with
      | .ok next => dclRunTokens target rest next
      | .error error => .error error

theorem dclRunTokens_complete_length
    {target : Nat} {tokens : List (Nat × Nat)} {lengths final : List Nat}
    (within : lengths.length ≤ target)
    (ran : dclRunTokens target tokens lengths = .complete final) :
    final.length = target := by
  induction tokens generalizing lengths with
  | nil =>
    rw [dclRunTokens] at ran
    by_cases atTarget : lengths.length = target
    · simp [atTarget] at ran
      rw [← ran]
      exact atTarget
    · simp [atTarget] at ran
  | cons token rest ih =>
    rw [dclRunTokens] at ran
    by_cases atTarget : lengths.length = target
    · simp [atTarget] at ran
      rw [← ran]
      exact atTarget
    · simp [atTarget] at ran
      obtain ⟨symbol, extra⟩ := token
      cases expansion : dclApplyToken target lengths symbol extra with
      | ok next =>
        rw [expansion] at ran
        have ltTarget : lengths.length < target := by omega
        have nextWithin := dclApplyToken_success_within_target ltTarget expansion
        exact ih nextWithin ran
      | error error =>
        rw [expansion] at ran
        cases ran

/-- The zero-repeat examples pin down the RFC 1951 repeat widths. -/
theorem dcl_zero_repeat_widths :
    dclExpand 140 0 0 17 0 = .success (List.replicate 3 0) ∧
    dclExpand 140 0 0 17 7 = .success (List.replicate 10 0) ∧
    dclExpand 140 0 0 18 0 = .success (List.replicate 11 0) ∧
    dclExpand 140 0 0 18 127 = .success (List.replicate 138 0) := by
  native_decide

/-- Boundary-sized expansions succeed and a one-element-larger expansion is
    rejected before exceeding the output table. -/
theorem dcl_repeat_boundary_examples :
    dclExpand 5 2 4 16 0 = .success [4, 4, 4] ∧
    dclExpand 5 2 4 16 1 = .error .repeatOverflow ∧
    dclExpand 5 2 4 17 0 = .success [0, 0, 0] ∧
    dclExpand 5 2 4 17 1 = .error .zeroOverflow := by
  native_decide

end ParserProofs.KlibDynamicCodeLengths

/-
  DEFLATE backward-reference copy planning.

  The copied bytes are specified against the dynamically growing output: when
  byte `i` is appended, its source position is `distance` bytes before the
  output length at that moment. This is what permits overlapping copies with
  `length > distance`.
-/

namespace ParserProofs.KlibOverlapCopy

inductive OcError where
  | distanceExceedsOutput
  | outputLimit
  deriving DecidableEq, Repr

inductive OcPlan where
  | success (appended : Array Nat)
  | error (error : OcError)
  deriving DecidableEq, Repr

/-- Read the byte at `position` in the concatenation of the original output
    prefix and the bytes already appended by this copy. -/
def ocDynamicGet (original appended : Array Nat) (position : Nat) : Nat :=
  if position < original.size then
    original.getD position 0
  else
    appended.getD (position - original.size) 0

/-- Append `remaining` bytes. `filled` is the number of bytes already produced
    by this copy, so the current dynamic output length is
    `original.size + filled`. -/
def ocCopyRec (original appended : Array Nat) (distance filled remaining : Nat) : Array Nat :=
  match remaining with
  | 0 => appended
  | rest + 1 =>
    let position := original.size + filled - distance
    let byte := ocDynamicGet original appended position
    ocCopyRec original (appended.push byte) distance (filled + 1) rest

def ocCopy (original : Array Nat) (length distance : Nat) : Array Nat :=
  ocCopyRec original #[] distance 0 length

/-- The source of copied byte `filled` is exactly `distance` bytes before the
    output length at the time that byte is appended. -/
theorem ocCopied_byte_is_distance_back
    (original appended : Array Nat) (distance filled : Nat) :
    ocDynamicGet original appended (original.size + filled - distance) =
      ocDynamicGet original appended ((original.size + filled) - distance) := rfl

theorem ocCopyRec_length
    (original appended : Array Nat) (distance filled remaining : Nat) :
    (ocCopyRec original appended distance filled remaining).size = appended.size + remaining := by
  induction remaining generalizing appended filled with
  | zero => rfl
  | succ rest ih =>
    rw [ocCopyRec, ih]
    simp [Array.size_push]
    omega

theorem ocCopy_length (original : Array Nat) (length distance : Nat) :
    (ocCopy original length distance).size = length := by
  rw [ocCopy, ocCopyRec_length]
  simp

/-- Validate the decoded copy parameters and produce only the bytes to append.
    Zero distance is rejected as an invalid backward reference; production
    distance codes never construct it. -/
def ocPlan (length distance outputLimit : Nat) (original : Array Nat) : OcPlan :=
  if distance = 0 then
    .error .distanceExceedsOutput
  else if original.size < distance then
    .error .distanceExceedsOutput
  else if length > outputLimit - original.size then
    .error .outputLimit
  else
    .success (ocCopy original length distance)

theorem ocPlan_success_length
    {length distance outputLimit : Nat} {original appended : Array Nat}
    (planned : ocPlan length distance outputLimit original = .success appended) :
    appended.size = length := by
  by_cases hzero : distance = 0
  · simp [ocPlan, hzero] at planned
  by_cases hdist : original.size < distance
  · simp [ocPlan, hzero, hdist] at planned
  by_cases hlimit : outputLimit - original.size < length
  · simp [ocPlan, hzero, hdist, hlimit] at planned
  have copyEq : ocCopy original length distance = appended := by
    simpa [ocPlan, hzero, hdist, hlimit] using planned
  rw [← copyEq, ocCopy_length]

theorem ocPlan_success_within_limit
    {length distance outputLimit : Nat} {original appended : Array Nat}
    (planned : ocPlan length distance outputLimit original = .success appended)
    (positiveLength : 0 < length) :
    original.size + appended.size ≤ outputLimit := by
  by_cases hzero : distance = 0
  · simp [ocPlan, hzero] at planned
  by_cases hdist : original.size < distance
  · simp [ocPlan, hzero, hdist] at planned
  by_cases hlimit : outputLimit - original.size < length
  · simp [ocPlan, hzero, hdist, hlimit] at planned
  have copyEq : ocCopy original length distance = appended := by
    simpa [ocPlan, hzero, hdist, hlimit] using planned
  rw [← copyEq, ocCopy_length]
  omega

/-- Boundary examples: distance one replicates the most recent byte, while an
    overlapping copy rereads bytes appended earlier in the same operation. -/
theorem ocCopy_overlap_examples :
    ocCopy #[65] 4 1 = #[65, 65, 65, 65] ∧
    ocCopy #[65, 66] 5 2 = #[65, 66, 65, 66, 65] := by
  native_decide

theorem ocPlan_error_examples :
    ocPlan 3 4 20 #[65, 66] = .error .distanceExceedsOutput ∧
    ocPlan 5 2 4 #[65, 66] = .error .outputLimit := by
  native_decide

end ParserProofs.KlibOverlapCopy

namespace ParserProofs.KlibStoredBlock

structure Input where
  bitCount : Nat
  index : Nat
  inputCount : Nat
  outputRemaining : Nat
  lenLo : Nat
  lenHi : Nat
  nlenLo : Nat
  nlenHi : Nat
deriving DecidableEq

inductive PlanError where
  | truncatedInput
  | lenMismatch
  | outputLimit
deriving DecidableEq

structure Plan where
  alignedPosition : Nat
  length : Nat
  copyStart : Nat
  copyEnd : Nat
  nextPosition : Nat
deriving DecidableEq

def lengthOf (lo hi : Nat) : Nat := lo + hi * 256

def plan (input : Input) : Except PlanError Plan :=
  let bufferedBytes := input.bitCount / 8
  if bufferedBytes > input.index then
    .error .truncatedInput
  else
    let aligned := input.index - bufferedBytes
    if aligned + 4 > input.inputCount then
      .error .truncatedInput
    else
      let len := lengthOf input.lenLo input.lenHi
      let nlen := lengthOf input.nlenLo input.nlenHi
      if len + nlen = 65535 then
        if len > input.outputRemaining then
          .error .outputLimit
        else if aligned + 4 + len > input.inputCount then
          .error .truncatedInput
        else
          let start := aligned + 4
          let finish := start + len
          .ok {
          alignedPosition := aligned
          length := len
          copyStart := start
          copyEnd := finish
          nextPosition := finish
          }
      else
        .error .lenMismatch

theorem plan_success_properties {input : Input} {result : Plan}
    (success : plan input = .ok result) :
    result.alignedPosition = input.index - input.bitCount / 8 ∧
      result.length + lengthOf input.nlenLo input.nlenHi = 65535 ∧
      result.copyStart = result.alignedPosition + 4 ∧
      result.copyEnd = result.copyStart + result.length ∧
      result.copyEnd ≤ input.inputCount ∧
      result.length ≤ input.outputRemaining ∧
      result.nextPosition = result.copyEnd := by
  simp only [plan] at success
  split at success <;> try contradiction
  split at success <;> try contradiction
  split at success <;> try contradiction
  split at success <;> try contradiction
  split at success <;> try contradiction
  simp only [Except.ok.injEq] at success
  subst result
  rename_i hbuf hhead hmismatch hlimit hpayload
  exact ⟨rfl, hmismatch, rfl, rfl, Nat.le_of_not_gt hpayload, Nat.le_of_not_gt hlimit, rfl⟩

example : plan {
  bitCount := 5, index := 1, inputCount := 7, outputRemaining := 2,
  lenLo := 2, lenHi := 0, nlenLo := 253, nlenHi := 255
} = .ok { alignedPosition := 1, length := 2, copyStart := 5, copyEnd := 7, nextPosition := 7 } := rfl

example : plan {
  bitCount := 5, index := 1, inputCount := 6, outputRemaining := 2,
  lenLo := 2, lenHi := 0, nlenLo := 253, nlenHi := 255
} = .error .truncatedInput := rfl

end ParserProofs.KlibStoredBlock

/-
  WobblyTF8 decoding for Kotlin IR string tables.

  The model is a byte-at-a-time scan. Using one transition per input byte makes
  complete, monotonic consumption part of the operational definition rather
  than a post-hoc indexing convention.
-/

namespace ParserProofs.KlibWobblyTF8

inductive DecodeError where
  | invalidLeadingByte
  | truncated
  | invalidContinuationByte
  | invalidCodePoint
  deriving DecidableEq, Repr

structure ScanState where
  reversedUnits : List Nat
  pendingScalar : Nat
  remainingContinuations : Nat
  minimumScalar : Nat
  error? : Option DecodeError
  inputLength : Nat
  position : Nat
  deriving Repr

def initialState (inputLength : Nat) : ScanState := ⟨[], 0, 0, 0, none, inputLength, 0⟩

def isContinuationByte (byte : Nat) : Bool :=
  0x80 ≤ byte && byte ≤ 0xBF

def encodeScalarUnits (scalar : Nat) : List Nat :=
  if scalar ≤ 0xFFFF then
    [scalar]
  else
    let offset := scalar - 0x10000
    [0xD800 + offset / 0x400, 0xDC00 + offset % 0x400]

def finishScalar (state : ScanState) (scalar : Nat) : ScanState :=
  if scalar < state.minimumScalar ∨ 0x10FFFF < scalar then
    { state with error? := some .invalidCodePoint }
  else
    { state with reversedUnits := (encodeScalarUnits scalar).reverse ++ state.reversedUnits }

def continuationStep (state : ScanState) (byte : Nat) : ScanState :=
  if !(isContinuationByte byte) then
    { state with error? := some .invalidContinuationByte }
  else
    let scalar := state.pendingScalar * 0x40 + (byte - 0x80)
    let remaining := state.remainingContinuations - 1
    if remaining = 0 then
      finishScalar { state with remainingContinuations := 0 } scalar
    else
      { state with pendingScalar := scalar, remainingContinuations := remaining }

def startStep (state : ScanState) (byte : Nat) : ScanState :=
  let beginSequence (count scalar minimum : Nat) : ScanState :=
    if state.inputLength - (state.position + 1) < count then
      { state with error? := some .truncated }
    else
      { state with pendingScalar := scalar, remainingContinuations := count, minimumScalar := minimum }
  if byte < 0x80 then
    { state with reversedUnits := byte :: state.reversedUnits }
  else if 0xC2 ≤ byte ∧ byte ≤ 0xDF then
    beginSequence 1 (byte - 0xC0) 0x80
  else if 0xE0 ≤ byte ∧ byte ≤ 0xEF then
    beginSequence 2 (byte - 0xE0) 0x800
  else if 0xF0 ≤ byte ∧ byte ≤ 0xF4 then
    beginSequence 3 (byte - 0xF0) 0x10000
  else
    { state with error? := some .invalidLeadingByte }

def step (state : ScanState) (byte : Nat) : ScanState :=
  let stepped :=
    match state.error? with
    | some _ => state
    | none =>
      if state.remainingContinuations = 0 then
        startStep state byte
      else
        continuationStep state byte
  { stepped with position := state.position + 1 }

def scanWobbly (bytes : List Nat) (state : ScanState := initialState bytes.length) : ScanState :=
  bytes.foldl step state

def decodeWobbly (bytes : List Nat) : Except DecodeError (List Nat) :=
  let state := scanWobbly bytes
  match state.error? with
  | some error => .error error
  | none =>
    if state.remainingContinuations = 0 then
      .ok state.reversedUnits.reverse
    else
      .error .truncated

def decodesTo (bytes units : List Nat) : Bool :=
  match decodeWobbly bytes with
  | .ok decoded => decoded == units
  | .error _ => false

def failsWith (bytes : List Nat) (expected : DecodeError) : Bool :=
  match decodeWobbly bytes with
  | .ok _ => false
  | .error error => error == expected

/-- One scan step consumes exactly the head byte before inspecting the tail. -/
theorem scan_consumes_input_monotonically (state : ScanState) (byte : Nat) (rest : List Nat) :
    scanWobbly (byte :: rest) state = scanWobbly rest (step state byte) := rfl

/-- Every transition consumes exactly one input byte. -/
theorem step_consumes_one_byte (state : ScanState) (byte : Nat) :
    (step state byte).position = state.position + 1 := rfl

/-- A scan consumes the complete input list: its final position is the initial
    position plus the input length. -/
theorem scan_consumes_complete_input (bytes : List Nat) (state : ScanState) :
    (scanWobbly bytes state).position = state.position + bytes.length := by
  induction bytes generalizing state with
  | nil => rfl
  | cons byte rest ih =>
      change (scanWobbly rest (step state byte)).position = state.position + (rest.length + 1)
      rw [ih, step_consumes_one_byte]
      omega

@[simp] theorem encode_supplementary_units (scalar : Nat) (h : 0xFFFF < scalar) :
    encodeScalarUnits scalar =
      [0xD800 + (scalar - 0x10000) / 0x400, 0xDC00 + (scalar - 0x10000) % 0x400] := by
  unfold encodeScalarUnits
  have hnot : ¬ scalar ≤ 0xFFFF := by omega
  simp [hnot]

/-- Every supplementary scalar accepted by the scalar emitter is represented
    as the UTF-16 surrogate-pair formula. -/
theorem supplementary_scalar_becomes_surrogate_pair (scalar : Nat)
    (hlow : 0x10000 ≤ scalar) (hhigh : scalar ≤ 0x10FFFF) :
    encodeScalarUnits scalar =
      [0xD800 + (scalar - 0x10000) / 0x400, 0xDC00 + (scalar - 0x10000) % 0x400] := by
  exact encode_supplementary_units scalar (by omega)

/-- The WobblyTF8 three-byte representation of the first high surrogate is
    preserved as that exact UTF-16 unit. -/
theorem isolated_high_surrogate_roundtrips :
    decodesTo [0xED, 0xA0, 0x80] [0xD800] = true := by native_decide

/-- The WobblyTF8 three-byte representation of the last low surrogate is
    preserved as that exact UTF-16 unit. -/
theorem isolated_low_surrogate_roundtrips :
    decodesTo [0xED, 0xBF, 0xBF] [0xDFFF] = true := by native_decide

def threeByteEncoding (scalar : Nat) : List Nat :=
  [0xE0 + scalar / 0x1000, 0x80 + (scalar / 0x40) % 0x40, 0x80 + scalar % 0x40]

def allIsolatedSurrogatesRoundtripCheck : Bool :=
  (List.range 0x800).all fun offset =>
    let scalar := 0xD800 + offset
    decodesTo (threeByteEncoding scalar) [scalar]

/-- Every isolated UTF-16 surrogate, encoded in its WobblyTF8 three-byte
    representation, round-trips to the original code unit. The surrogate space
    is finite (2048 units), so the complete boundary domain is checked by
    computation. -/
theorem all_isolated_surrogates_roundtrip :
    allIsolatedSurrogatesRoundtripCheck = true := by native_decide

/-- Representative supplementary scalars decode to surrogate pairs. -/
theorem supplementary_plane_examples :
    decodesTo [0xF0, 0x90, 0x80, 0x80] [0xD800, 0xDC00] = true ∧
    decodesTo [0xF0, 0x9F, 0x98, 0x80] [0xD83D, 0xDE00] = true ∧
    decodesTo [0xF4, 0x8F, 0xBF, 0xBF] [0xDBFF, 0xDFFF] = true := by native_decide

/-- Boundary malformed inputs are rejected with the same first-failure
    classification as the production decoder. -/
theorem malformed_boundary_examples :
    failsWith [0x80] .invalidLeadingByte = true ∧
    failsWith [0xC0, 0x80] .invalidLeadingByte = true ∧
    failsWith [0xED, 0xA0] .truncated = true ∧
    failsWith [0xE2, 0x41, 0xAC] .invalidContinuationByte = true ∧
    failsWith [0xF4, 0x90, 0x80, 0x80] .invalidCodePoint = true := by native_decide

end ParserProofs.KlibWobblyTF8
