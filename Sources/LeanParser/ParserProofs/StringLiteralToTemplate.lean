set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.StringLiteralScan

inductive QuoteKind where
  | regular
  | raw
  | multiDollar (dollarCount : Nat)
  | multiDollarRaw (dollarCount : Nat)
  deriving DecidableEq, Repr

inductive Token where
  | quote (kind : QuoteKind)
  | templateExpressionStart
  | templateExpressionEnd
  | templateSimpleNameStart
  | other
  | eof
  deriving DecidableEq, Repr

structure Input where
  count : Nat
  read : Nat → Token

inductive Stop where
  | closingQuote
  | endOfInput
  | unterminatedInterpolation
  | fuelExhausted
  deriving DecidableEq, Repr

structure Interpolations where
  simpleName : Bool := false
  expression : Bool := false
  deriving DecidableEq, Repr

structure Result where
  stop : Stop
  endIndex : Nat
  interpolations : Interpolations
  deriving DecidableEq, Repr

def scanBody (input : Input) (delimiter : QuoteKind) (cursor depth : Nat)
    (interpolations : Interpolations) : Nat → Result
  | 0 => ⟨.fuelExhausted, cursor, interpolations⟩
  | fuel + 1 =>
    if cursor < input.count then
      match input.read cursor with
      | .quote kind =>
        if depth == 0 && kind == delimiter then
          ⟨.closingQuote, cursor + 1, interpolations⟩
        else
          scanBody input delimiter (cursor + 1) depth interpolations fuel
      | .templateExpressionStart =>
        let nextInterpolations :=
          if depth == 0 then { interpolations with expression := true } else interpolations
        scanBody input delimiter (cursor + 1) (depth + 1) nextInterpolations fuel
      | .templateExpressionEnd =>
        let nextDepth := if depth == 0 then 0 else depth - 1
        scanBody input delimiter (cursor + 1) nextDepth interpolations fuel
      | .templateSimpleNameStart =>
        let nextInterpolations :=
          if depth == 0 then { interpolations with simpleName := true } else interpolations
        scanBody input delimiter (cursor + 1) depth nextInterpolations fuel
      | .eof =>
        let stop := if depth == 0 then .endOfInput else .unterminatedInterpolation
        ⟨stop, cursor + 1, interpolations⟩
      | .other => scanBody input delimiter (cursor + 1) depth interpolations fuel
    else
      let stop := if depth == 0 then .endOfInput else .unterminatedInterpolation
      ⟨stop, cursor, interpolations⟩

theorem matchingQuoteStopsImmediately
    (input : Input) (delimiter : QuoteKind) (cursor fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (matching : input.read cursor = .quote delimiter) :
    scanBody input delimiter cursor 0 interpolations (fuel + 1) =
      ⟨.closingQuote, cursor + 1, interpolations⟩ := by
  simp [scanBody, within, matching]

theorem matchingQuoteInsideInterpolationContinues
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (nested : depth > 0)
    (matching : input.read cursor = .quote delimiter) :
    scanBody input delimiter cursor depth interpolations (fuel + 1) =
      scanBody input delimiter (cursor + 1) depth interpolations fuel := by
  simp [scanBody, within, matching, Nat.ne_of_gt nested]

theorem mismatchingQuoteContinues
    (input : Input) (delimiter kind : QuoteKind) (cursor fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (mismatch : kind ≠ delimiter)
    (token : input.read cursor = .quote kind) :
    scanBody input delimiter cursor 0 interpolations (fuel + 1) =
      scanBody input delimiter (cursor + 1) 0 interpolations fuel := by
  simp [scanBody, within, token, mismatch]

theorem templateEndRestoresOuterLevel
    (input : Input) (delimiter : QuoteKind) (cursor fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (templateEnd : input.read cursor = .templateExpressionEnd) :
    scanBody input delimiter cursor 1 interpolations (fuel + 1) =
      scanBody input delimiter (cursor + 1) 0 interpolations fuel := by
  simp [scanBody, within, templateEnd]

theorem eofStopsAtItsResumePosition
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (eof : input.read cursor = .eof) :
    (scanBody input delimiter cursor depth interpolations (fuel + 1)).endIndex = cursor + 1 := by
  simp [scanBody, within, eof]

theorem exhaustedInputStopsAtResumePosition
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations)
    (atEnd : cursor = input.count) :
    (scanBody input delimiter cursor depth interpolations (fuel + 1)).stop =
        (if depth == 0 then .endOfInput else .unterminatedInterpolation) ∧
      (scanBody input delimiter cursor depth interpolations (fuel + 1)).endIndex = cursor := by
  simp [scanBody, atEnd]

theorem scanEndIndexWithinInput
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations) (valid : cursor ≤ input.count) :
    cursor ≤ (scanBody input delimiter cursor depth interpolations fuel).endIndex ∧
      (scanBody input delimiter cursor depth interpolations fuel).endIndex ≤ input.count := by
  induction fuel generalizing cursor depth interpolations <;> grind [scanBody]

theorem scanFuelDoesNotExhaust
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations)
    (valid : cursor ≤ input.count)
    (enough : input.count - cursor + 1 ≤ fuel) :
    (scanBody input delimiter cursor depth interpolations fuel).stop ≠ .fuelExhausted := by
  induction fuel generalizing cursor depth interpolations <;> grind [scanBody]

end ParserProofs.StringLiteralScan
end

section
namespace ParserProofs.StringTemplateLowering

inductive Step where
  | literal (index : Nat)
  | interpolate (index : Nat)
  | empty
  | useFirst
  | concatenate (right : Nat)
  deriving DecidableEq, Repr

def lowerParts (kinds : ByteArray) : Array Step := Id.run do
  let mut steps := #[]
  for index in [:kinds.size] do
    steps := steps.push (if kinds[index]! == 0 then .literal index else .interpolate index)
  return steps

def finish (count : Nat) : Array Step :=
  if count == 0 then #[.empty]
  else #[.useFirst] ++ (Array.range (count - 1)).map (fun index => .concatenate (index + 1))

def plan (kinds : ByteArray) : Array Step :=
  lowerParts kinds ++ finish kinds.size

inductive Conversion where
  | identity
  | nullableString
  | runtime
  deriving DecidableEq, Repr

def conversion (hasType exactString stringBase nullable : Bool) : Conversion :=
  if !hasType || exactString then .identity
  else if stringBase && nullable then .nullableString
  else .runtime

theorem empty_template : plan ⟨#[]⟩ = #[.empty] := by decide +kernel

theorem single_part_is_returned : plan ⟨#[1]⟩ = #[.interpolate 0, .useFirst] := by decide +kernel

theorem all_parts_are_lowered_before_left_associated_concatenation :
    plan ⟨#[0, 1, 1, 0]⟩ =
      #[.literal 0, .interpolate 1, .interpolate 2, .literal 3,
        .useFirst, .concatenate 1, .concatenate 2, .concatenate 3] := by decide +kernel

theorem absent_type_and_exact_string_are_identity :
    conversion false false false false = .identity ∧ conversion true true true false = .identity :=
  ⟨rfl, rfl⟩

theorem nullable_string_has_own_conversion :
    conversion true false true true = .nullableString ∧ conversion true false false true = .runtime :=
  ⟨rfl, rfl⟩

end ParserProofs.StringTemplateLowering
end
