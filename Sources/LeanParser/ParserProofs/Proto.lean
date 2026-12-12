import ParserProofs.LEB128
import Init.Omega

set_option warningAsError true

namespace ParserProofs.ProtoVarint

structure Input where
  count : Nat
  read : Nat → Nat

inductive Result where
  | success (value next : Nat)
  | truncated (next : Nat)
  | overflow (next : Nat)
  deriving DecidableEq, Repr

def widthLimit (lastByteLimit : Nat) : Nat → Nat
  | 0 => lastByteLimit
  | slots + 1 => 128 * widthLimit lastByteLimit slots

def decodeFrom (input : Input) (lastByteLimit offset : Nat) : Nat → Result
  | 0 =>
    if offset < input.count then
      let byte := input.read offset
      if byte < lastByteLimit then .success byte (offset + 1) else .overflow (offset + 1)
    else .truncated offset
  | slots + 1 =>
    if offset < input.count then
      let byte := input.read offset
      if byte < 128 then .success byte (offset + 1)
      else
        match decodeFrom input lastByteLimit (offset + 1) slots with
        | .success tail next => .success (byte % 128 + 128 * tail) next
        | .truncated next => .truncated next
        | .overflow next => .overflow next
    else .truncated offset

def decode (input : Input) : Result := decodeFrom input 2 0 9

def decodeUInt32 (input : Input) : Result := decodeFrom input 16 0 4

theorem decodeFrom_read_window (input other : Input) (count : input.count = other.count)
    (lastByteLimit offset slots : Nat)
    (sameBytes : ∀ index, offset ≤ index → index ≤ offset + slots → index < input.count →
      input.read index = other.read index) :
    decodeFrom input lastByteLimit offset slots = decodeFrom other lastByteLimit offset slots := by
  induction slots generalizing offset with
  | zero =>
    by_cases inBounds : offset < input.count
    · have same := sameBytes offset (by omega) (by omega) inBounds
      simp [decodeFrom, inBounds, ← count, same]
    · simp [decodeFrom, inBounds, ← count]
  | succ slots ih =>
    by_cases inBounds : offset < input.count
    · have same := sameBytes offset (by omega) (by omega) inBounds
      have tail := ih (offset + 1) (by
        intro index lower upper valid
        exact sameBytes index (by omega) (by omega) valid)
      simp [decodeFrom, inBounds, ← count, same, tail]
    · simp [decodeFrom, inBounds, ← count]

inductive Reads (input : Input) : Nat → List Nat → Prop where
  | empty : Reads input offset []
  | step (inBounds : offset < input.count) (rest : Reads input (offset + 1) bytes) :
      Reads input offset (input.read offset :: bytes)

theorem Reads.endInBounds (path : Reads input offset bytes) (start : offset ≤ input.count) :
    offset + bytes.length ≤ input.count := by
  induction path with
  | empty => simpa
  | step inBounds _ ih =>
    simp only [List.length_cons]
    have bound := ih (by omega)
    omega

theorem Reads.split (path : Reads input offset (byte :: rest)) :
    offset < input.count ∧ input.read offset = byte ∧ Reads input (offset + 1) rest := by
  cases path with
  | step inBounds tail => exact ⟨inBounds, rfl, tail⟩

def Specification (input : Input) (lastByteLimit offset slots : Nat) : Result → Prop
  | .success value next =>
    ∃ continuedBytes last, Reads input offset (continuedBytes ++ [last]) ∧
      (∀ b ∈ continuedBytes, 128 ≤ b) ∧ continuedBytes.length ≤ slots ∧
      last < (if continuedBytes.length = slots then lastByteLimit else 128) ∧
      value = LEB128.decodeUnsigned (continuedBytes ++ [last]) ∧
      value < widthLimit lastByteLimit slots ∧ next = offset + continuedBytes.length + 1
  | .truncated next =>
    ∃ continuedBytes, Reads input offset continuedBytes ∧ (∀ b ∈ continuedBytes, 128 ≤ b) ∧
      continuedBytes.length ≤ slots ∧ next = offset + continuedBytes.length ∧ next = input.count
  | .overflow next =>
    ∃ continuedBytes last, Reads input offset (continuedBytes ++ [last]) ∧
      (∀ b ∈ continuedBytes, 128 ≤ b) ∧ continuedBytes.length = slots ∧
      lastByteLimit ≤ last ∧ next = offset + slots + 1

private theorem widthLimit_pos (lastByteLimit slots : Nat) (positive : 0 < lastByteLimit) :
    0 < widthLimit lastByteLimit slots := by
  induction slots with
  | zero => exact positive
  | succ slots ih =>
    simp only [widthLimit]
    omega

theorem decodeFrom_spec (input : Input) (lastByteLimit offset slots : Nat)
    (positive : 0 < lastByteLimit) (terminalBound : lastByteLimit ≤ 128) (start : offset ≤ input.count) :
    Specification input lastByteLimit offset slots (decodeFrom input lastByteLimit offset slots) := by
  induction slots generalizing offset with
  | zero =>
    by_cases inBounds : offset < input.count
    · by_cases valid : input.read offset < lastByteLimit
      · have terminal : ¬ 128 ≤ input.read offset := by omega
        simp only [decodeFrom, inBounds, if_true, valid, Specification]
        refine ⟨[], input.read offset, .step inBounds .empty, ?_⟩
        simp [valid, LEB128.decodeUnsigned, terminal, widthLimit]
      · simp only [decodeFrom, inBounds, if_true, valid, if_false, Specification]
        exact ⟨[], input.read offset, .step inBounds .empty, by simp, rfl, by omega, by simp⟩
    · simp only [decodeFrom, inBounds, if_false, Specification]
      exact ⟨[], .empty, by simp, by simp, by simp, by omega⟩
  | succ slots ih =>
    by_cases inBounds : offset < input.count
    · by_cases terminal : input.read offset < 128
      · have valueBound : input.read offset < widthLimit lastByteLimit (slots + 1) := by
          have := widthLimit_pos lastByteLimit slots positive
          simp only [widthLimit]
          omega
        have notContinued : ¬ 128 ≤ input.read offset := by omega
        simp only [decodeFrom, inBounds, if_true, terminal, Specification]
        refine ⟨[], input.read offset, .step inBounds .empty, ?_⟩
        simp [terminal, LEB128.decodeUnsigned, notContinued, valueBound]
      · have continued : 128 ≤ input.read offset := by omega
        have tailSpec := ih (offset + 1) (by omega)
        cases result : decodeFrom input lastByteLimit (offset + 1) slots with
        | success tail next =>
          rw [result] at tailSpec
          obtain ⟨continuedBytes, last, path, allContinued, lengthBound, lastBound, value, bound, atNext⟩ := tailSpec
          simp only [decodeFrom, inBounds, if_true, terminal, if_false, result, Specification]
          refine ⟨input.read offset :: continuedBytes, last, .step inBounds path,
            by simpa [continued] using allContinued, by simpa using lengthBound,
            by simpa using lastBound, ?_, ?_, ?_⟩
          · simp [LEB128.decodeUnsigned, continued, value]
          · simp only [widthLimit]
            omega
          · simp only [List.length_cons]
            omega
        | truncated next =>
          rw [result] at tailSpec
          obtain ⟨continuedBytes, path, allContinued, lengthBound, atNext, atEnd⟩ := tailSpec
          simp only [decodeFrom, inBounds, if_true, terminal, if_false, result, Specification]
          refine ⟨input.read offset :: continuedBytes, .step inBounds path,
            by simpa [continued] using allContinued, by simpa using lengthBound, ?_, atEnd⟩
          simp only [List.length_cons]
          omega
        | overflow next =>
          rw [result] at tailSpec
          obtain ⟨continuedBytes, last, path, allContinued, length, lastBound, atNext⟩ := tailSpec
          simp only [decodeFrom, inBounds, if_true, terminal, if_false, result, Specification]
          exact ⟨input.read offset :: continuedBytes, last, .step inBounds path, by simpa [continued] using allContinued,
            by simpa using length, lastBound, by omega⟩
    · simp only [decodeFrom, inBounds, if_false, Specification]
      exact ⟨[], .empty, by simp, by simp, by simp, by omega⟩

theorem decode_spec (input : Input) : Specification input 2 0 9 (decode input) :=
  decodeFrom_spec input 2 0 9 (by decide) (by decide) (Nat.zero_le _)

theorem decodeUInt32_spec (input : Input) : Specification input 16 0 4 (decodeUInt32 input) :=
  decodeFrom_spec input 16 0 4 (by decide) (by decide) (Nat.zero_le _)

theorem decodeUInt32_success_bounds (success : decodeUInt32 input = .success value next) :
    value < 2^32 ∧ 0 < next ∧ next ≤ min 5 input.count := by
  have spec := decodeUInt32_spec input
  rw [success] at spec
  obtain ⟨continuedBytes, last, path, _, lengthBound, _, _, valueBound, nextEq⟩ := spec
  have bytesEnd := path.endInBounds (Nat.zero_le _)
  simp at bytesEnd
  refine ⟨valueBound, ?_, ?_⟩
  · omega
  · simp only [Nat.le_min]
    omega

theorem decode_success_uint64 (success : decode input = .success value next) : value < 2^64 := by
  have spec := decode_spec input
  rw [success] at spec
  obtain ⟨_, _, _, _, _, _, _, bound, _⟩ := spec
  exact bound

theorem decode_read_bound (input : Input) :
    match decode input with
    | .success _ next | .truncated next | .overflow next => next ≤ min 10 input.count := by
  have spec := decode_spec input
  cases result : decode input with
  | success value next =>
    rw [result] at spec
    obtain ⟨continuedBytes, last, path, _, lengthBound, _, _, _, atNext⟩ := spec
    have bound := path.endInBounds (Nat.zero_le _)
    simp at bound
    simp only [Nat.le_min]
    omega
  | truncated next =>
    rw [result] at spec
    obtain ⟨continuedBytes, _, _, lengthBound, atNext, atEnd⟩ := spec
    simp only [Nat.le_min]
    omega
  | overflow next =>
    rw [result] at spec
    obtain ⟨continuedBytes, last, path, _, length, _, atNext⟩ := spec
    have bound := path.endInBounds (Nat.zero_le _)
    simp [length] at bound
    simp only [Nat.le_min]
    omega

theorem decodeFrom_encodeUnsigned (path : Reads input offset (LEB128.encodeUnsigned n))
    (fits : n < widthLimit 2 slots) :
    decodeFrom input 2 offset slots = .success n (offset + (LEB128.encodeUnsigned n).length) := by
  induction slots generalizing offset n with
  | zero =>
    have small : n < 2 := fits
    rw [LEB128.encodeUnsigned.eq_1, if_pos (show n < 128 by omega)] at path ⊢
    obtain ⟨inBounds, byte, _⟩ := path.split
    simp [decodeFrom, inBounds, byte, small]
  | succ slots ih =>
    by_cases small : n < 128
    · rw [LEB128.encodeUnsigned.eq_1, if_pos small] at path ⊢
      obtain ⟨inBounds, byte, _⟩ := path.split
      simp [decodeFrom, inBounds, byte, small]
    · have encoded : LEB128.encodeUnsigned n = (n % 128 + 128) :: LEB128.encodeUnsigned (n / 128) := by
        rw [LEB128.encodeUnsigned.eq_1, if_neg small]
      rw [encoded] at path ⊢
      obtain ⟨inBounds, byte, tail⟩ := path.split
      have tailFits : n / 128 < widthLimit 2 slots := by
        simp only [widthLimit] at fits
        omega
      have continued : 128 ≤ n % 128 + 128 := by omega
      have value := LEB128.decodeUnsigned_encodeUnsigned n
      rw [encoded, LEB128.decodeUnsigned, if_pos continued, LEB128.decodeUnsigned_encodeUnsigned] at value
      simp only [decodeFrom, inBounds, if_true, byte, show ¬ n % 128 + 128 < 128 by omega,
        if_false, ih tail tailFits, value, List.length_cons]
      congr 1
      omega

theorem decode_encodeUnsigned (path : Reads input 0 (LEB128.encodeUnsigned n)) (fits : n < 2^64) :
    decode input = .success n (LEB128.encodeUnsigned n).length := by
  simpa [decode] using decodeFrom_encodeUnsigned (slots := 9) path fits

end ParserProofs.ProtoVarint

namespace ParserProofs.ProtoFields

structure Input where
  count : Nat
  read : Nat → Nat

inductive ScanError where
  | invalidTag (tag : Nat)
  | unsupportedWire (wire field : Nat)
  | truncatedVarint
  | overflowVarint
  | lengthTooLarge
  | truncatedLength
  | truncatedFixed32
  | truncatedFixed64
  | scanLimit
  deriving DecidableEq, Repr

structure ParsedValue where
  value : Nat
  payloadStart : Nat
  payloadLength : Nat
  entryEnd : Nat
  deriving DecidableEq, Repr

structure Entry where
  field : Nat
  wire : Nat
  value : Nat
  payloadStart : Nat
  payloadLength : Nat
  entryStart : Nat
  entryEnd : Nat
  deriving DecidableEq, Repr

private def protoInput (input : Input) : ProtoVarint.Input :=
  ⟨input.count, input.read⟩

private def readVarint (input : Input) (position : Nat) : Except ScanError (Nat × Nat) :=
  match ProtoVarint.decodeFrom (protoInput input) 2 position 9 with
  | .success value next => .ok (value, next)
  | .truncated _ => .error .truncatedVarint
  | .overflow _ => .error .overflowVarint

private def littleEndian (input : Input) (start width : Nat) : Nat :=
  (List.range width).foldl
    (fun accumulated index => accumulated + input.read (start + index) * 256 ^ index) 0

def readLengthDelimited (input : Input) (position : Nat) : Except ScanError ParsedValue :=
  match readVarint input position with
  | .error error => .error error
  | .ok (rawLength, afterLength) =>
    if 9223372036854775807 < rawLength then
      .error .lengthTooLarge
    else if afterLength + rawLength ≤ input.count then
      .ok ⟨0, afterLength, rawLength, afterLength + rawLength⟩
    else
      .error .truncatedLength

/-- Parses the payload after a tag. `value` is numeric for scalar fields;
    length-delimited fields expose `payloadStart` and `payloadLength` instead. -/
def parseValue (input : Input) (afterTag field wire : Nat) : Except ScanError ParsedValue :=
  if wire = 0 then
    match readVarint input afterTag with
    | .error error => .error error
    | .ok (value, next) => .ok ⟨value, afterTag, next - afterTag, next⟩
  else if wire = 1 then
    if afterTag + 8 ≤ input.count then
      .ok ⟨littleEndian input afterTag 8, afterTag, 8, afterTag + 8⟩
    else
      .error .truncatedFixed64
  else if wire = 2 then
    readLengthDelimited input afterTag
  else if wire = 5 then
    if afterTag + 4 ≤ input.count then
      .ok ⟨littleEndian input afterTag 4, afterTag, 4, afterTag + 4⟩
    else
      .error .truncatedFixed32
  else
    .error (.unsupportedWire wire field)

/-- Scans one protobuf message. Entries are in input order, including repeated
    occurrences of the same field number. Fuel is bounded by the input size;
    every accepted field consumes at least one tag byte and one payload/length
    byte, so `input.count + 1` cannot be exhausted by a successful scan. -/
def scanFrom (input : Input) (position : Nat) : Nat → Except ScanError (List Entry × Nat)
  | 0 =>
    if input.count ≤ position then .ok ([], position) else .error .scanLimit
  | fuel + 1 =>
    if input.count ≤ position then
      .ok ([], position)
    else
      match readVarint input position with
      | .error error => .error error
      | .ok (tag, afterTag) =>
        if tag / 8 = 0 ∨ 0x1FFFFFFF < tag / 8 then
          .error (.invalidTag tag)
        else
          match parseValue input afterTag (tag / 8) (tag % 8) with
          | .error error => .error error
          | .ok parsed =>
            match scanFrom input parsed.entryEnd fuel with
            | .error error => .error error
            | .ok (rest, endPosition) =>
              .ok (⟨tag / 8, tag % 8, parsed.value, parsed.payloadStart, parsed.payloadLength,
                position, parsed.entryEnd⟩ :: rest, endPosition)

def scan (input : Input) : Except ScanError (List Entry × Nat) :=
  scanFrom input 0 (input.count + 1)

inductive Contiguous : Nat → List Entry → Nat → Prop where
  | nil (position : Nat) : Contiguous position [] position
  | cons (entry : Entry) (rest : List Entry) (start endPosition : Nat) :
      entry.entryStart = start →
      Contiguous entry.entryEnd rest endPosition →
      Contiguous start (entry :: rest) endPosition

def EntryBounded (input : Input) (entry : Entry) : Prop :=
  entry.entryStart < entry.entryEnd ∧
  entry.entryEnd ≤ input.count ∧
  entry.payloadStart + entry.payloadLength ≤ entry.entryEnd

private theorem decodeFrom_success_bounds (input : ProtoVarint.Input) (offset slots value next : Nat)
    (start : offset ≤ input.count)
    (success : ProtoVarint.decodeFrom input 2 offset slots = .success value next) :
    offset < next ∧ next ≤ input.count := by
  have specification := ProtoVarint.decodeFrom_spec input 2 offset slots (by decide) (by decide) start
  rw [success] at specification
  obtain ⟨continuedBytes, last, path, _, _, _, _, _, atNext⟩ := specification
  have bytesEnd := path.endInBounds start
  simp at bytesEnd
  constructor <;> omega

private theorem readVarint_success_bounds (input : Input) (position value next : Nat)
    (positionBound : position ≤ input.count)
    (success : readVarint input position = .ok (value, next)) :
    position < next ∧ next ≤ input.count := by
  unfold readVarint at success
  cases decoded : ProtoVarint.decodeFrom (protoInput input) 2 position 9 with
  | success decodedValue decodedNext =>
    simp only [decoded] at success
    injection success with resultEquality
    injection resultEquality with valueEquality nextEquality
    subst decodedValue
    subst decodedNext
    exact decodeFrom_success_bounds (protoInput input) position 9 value next positionBound decoded
  | truncated consumed => simp [decoded] at success
  | overflow consumed => simp [decoded] at success

theorem readLengthDelimited_spec (input : Input) (position : Nat) :
    readLengthDelimited input position =
      match ProtoVarint.decodeFrom (protoInput input) 2 position 9 with
      | .truncated _ => .error .truncatedVarint
      | .overflow _ => .error .overflowVarint
      | .success length payloadStart =>
        if length < 2^63 then
          if length ≤ input.count - payloadStart ∧ payloadStart ≤ input.count then
            .ok ⟨0, payloadStart, length, payloadStart + length⟩
          else .error .truncatedLength
        else .error .lengthTooLarge := by
  unfold readLengthDelimited readVarint
  cases decoded : ProtoVarint.decodeFrom (protoInput input) 2 position 9 with
  | success length payloadStart =>
    have intBound : ¬ (9223372036854775807 < length) ↔ length < 2^63 := by omega
    have rangeBound : payloadStart + length ≤ input.count ↔
        length ≤ input.count - payloadStart ∧ payloadStart ≤ input.count := by omega
    by_cases fits : length < 2^63
    · simp [fits, intBound.mpr fits, rangeBound]
    · have tooLarge : 9223372036854775807 < length := by omega
      simp [fits, tooLarge]
  | truncated next => rfl
  | overflow next => rfl

theorem readLengthDelimited_read_window (input other : Input) (position : Nat)
    (count : input.count = other.count)
    (sameBytes : ∀ index, position ≤ index → index < position + 10 → index < input.count →
      input.read index = other.read index) :
    readLengthDelimited input position = readLengthDelimited other position := by
  have decoded := ProtoVarint.decodeFrom_read_window (protoInput input) (protoInput other)
    count 2 position 9 (by
      intro index lower upper valid
      exact sameBytes index lower (by omega) valid)
  rw [readLengthDelimited_spec, readLengthDelimited_spec, decoded, count]

theorem parseValue_lengthDelimited (input : Input) (position field : Nat) :
    parseValue input position field 2 = readLengthDelimited input position := by
  simp [parseValue]

theorem unsupported_wire_rejected (input : Input) (afterTag field wire : Nat)
    (notVarint : wire ≠ 0) (notFixed64 : wire ≠ 1)
    (notLengthDelimited : wire ≠ 2) (notFixed32 : wire ≠ 5) :
    parseValue input afterTag field wire = .error (.unsupportedWire wire field) := by
  simp [parseValue, notVarint, notFixed64, notLengthDelimited, notFixed32]

private theorem parseValue_success_properties (input : Input) (afterTag field wire : Nat)
    (parsed : ParsedValue) (afterTagBound : afterTag ≤ input.count)
    (success : parseValue input afterTag field wire = .ok parsed) :
    afterTag < parsed.entryEnd ∧
    parsed.entryEnd ≤ input.count ∧
    parsed.payloadStart + parsed.payloadLength ≤ parsed.entryEnd := by
  unfold parseValue at success
  split at success
  · next wireIsVarint =>
    cases decoded : readVarint input afterTag with
    | error error => simp [decoded] at success
    | ok result =>
      obtain ⟨value, next⟩ := result
      simp [decoded] at success
      subst parsed
      dsimp
      have bounds := readVarint_success_bounds input afterTag value next afterTagBound decoded
      constructor
      · exact bounds.1
      constructor
      · exact bounds.2
      · omega
  · split at success
    · next wireIsFixed64 =>
      split at success
      · next fits =>
        simp at success
        subst parsed
        dsimp
        constructor
        · omega
        constructor
        · omega
        · omega
      · contradiction
    · split at success
      · next wireIsLengthDelimited =>
        unfold readLengthDelimited at success
        cases decoded : readVarint input afterTag with
        | error error => simp [decoded] at success
        | ok result =>
          obtain ⟨rawLength, afterLength⟩ := result
          simp [decoded] at success
          split at success
          · contradiction
          · split at success
            · next fits =>
              simp at success
              subst parsed
              dsimp
              have bounds := readVarint_success_bounds input afterTag rawLength afterLength afterTagBound decoded
              constructor
              · omega
              constructor
              · omega
              · omega
            · contradiction
      · split at success
        · next wireIsFixed32 =>
          split at success
          · next fits =>
            simp at success
            subst parsed
            dsimp
            constructor
            · omega
            constructor
            · omega
            · omega
          · contradiction
        · contradiction

theorem scanFrom_success_properties (input : Input) (position endPosition : Nat) (fuel : Nat)
    (entries : List Entry) (positionBound : position ≤ input.count)
    (success : scanFrom input position fuel = .ok (entries, endPosition)) :
    position ≤ endPosition ∧ endPosition ≤ input.count ∧
      Contiguous position entries endPosition ∧
      ∀ entry ∈ entries, EntryBounded input entry := by
  induction fuel generalizing position entries endPosition with
  | zero =>
    rw [scanFrom] at success
    by_cases atEnd : input.count ≤ position
    · rw [if_pos atEnd] at success
      simp at success
      obtain ⟨entriesEmpty, endIsPosition⟩ := success
      subst entries
      subst endPosition
      exact ⟨Nat.le_refl _, positionBound, .nil position, by simp⟩
    · rw [if_neg atEnd] at success
      contradiction
  | succ fuel ih =>
    rw [scanFrom] at success
    by_cases atEnd : input.count ≤ position
    · rw [if_pos atEnd] at success
      simp at success
      obtain ⟨entriesEmpty, endIsPosition⟩ := success
      subst entries
      subst endPosition
      exact ⟨Nat.le_refl _, positionBound, .nil position, by simp⟩
    · rw [if_neg atEnd] at success
      cases tagResult : readVarint input position with
      | error error =>
        simp only [tagResult] at success
        contradiction
      | ok tagAndNext =>
        obtain ⟨tag, afterTag⟩ := tagAndNext
        simp only [tagResult] at success
        have tagBounds := readVarint_success_bounds input position tag afterTag positionBound tagResult
        by_cases invalidTag : tag / 8 = 0 ∨ 0x1FFFFFFF < tag / 8
        · rw [if_pos invalidTag] at success
          contradiction
        · rw [if_neg invalidTag] at success
          cases valueResult : parseValue input afterTag (tag / 8) (tag % 8) with
          | error error =>
            simp only [valueResult] at success
            contradiction
          | ok parsed =>
            simp only [valueResult] at success
            cases restResult : scanFrom input parsed.entryEnd fuel with
            | error error =>
              simp only [restResult] at success
              contradiction
            | ok restAndEnd =>
              obtain ⟨rest, scanEnd⟩ := restAndEnd
              simp only [restResult] at success
              simp at success
              obtain ⟨entriesEquality, endEquality⟩ := success
              subst entries
              subst endPosition
              have valueProperties := parseValue_success_properties input afterTag (tag / 8) (tag % 8) parsed
                tagBounds.2 valueResult
              have restProperties := ih parsed.entryEnd scanEnd rest valueProperties.2.1 restResult
              constructor
              · omega
              constructor
              · exact restProperties.2.1
              constructor
              · exact .cons ⟨tag / 8, tag % 8, parsed.value, parsed.payloadStart, parsed.payloadLength,
                  position, parsed.entryEnd⟩ rest position scanEnd rfl restProperties.2.2.1
              · intro entry membership
                rcases List.mem_cons.mp membership with rfl | inRest
                · show position < parsed.entryEnd ∧ parsed.entryEnd ≤ input.count ∧
                    parsed.payloadStart + parsed.payloadLength ≤ parsed.entryEnd
                  exact ⟨by omega, valueProperties.2.1, valueProperties.2.2⟩
                · exact restProperties.2.2.2 entry inRest

theorem scan_success_properties (input : Input) (entries : List Entry) (endPosition : Nat)
    (success : scan input = .ok (entries, endPosition)) :
    endPosition ≤ input.count ∧ Contiguous 0 entries endPosition ∧
      ∀ entry ∈ entries, EntryBounded input entry := by
  have properties := scanFrom_success_properties input 0 endPosition (input.count + 1) entries
    (Nat.zero_le _) (by simpa [scan] using success)
  exact ⟨properties.2.1, properties.2.2.1, properties.2.2.2⟩

def unsupportedWireExampleCheck : Bool :=
  match scan ⟨1, fun _ => 0x0B⟩ with
  | .error (.unsupportedWire 3 1) => true
  | _ => false

def repeatedFieldExampleCheck : Bool :=
  match scan ⟨4, fun index => [0x08, 0x01, 0x08, 0x02].getD index 0⟩ with
  | .ok ([first, second], 4) =>
    first.field = 1 ∧ first.wire = 0 ∧ first.value = 1 ∧ first.entryStart = 0 ∧ first.entryEnd = 2 ∧
      second.field = 1 ∧ second.wire = 0 ∧ second.value = 2 ∧ second.entryStart = 2 ∧ second.entryEnd = 4
  | _ => false

theorem unsupported_wire_example : unsupportedWireExampleCheck = true := by native_decide

theorem repeated_fields_keep_input_order_example : repeatedFieldExampleCheck = true := by native_decide

end ParserProofs.ProtoFields
