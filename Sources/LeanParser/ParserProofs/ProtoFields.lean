import ParserProofs.ProtoVarint
import Init.Omega

set_option warningAsError true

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
