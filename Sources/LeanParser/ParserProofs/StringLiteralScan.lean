set_option warningAsError true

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
  induction fuel generalizing cursor depth interpolations with
  | zero => simp [scanBody, valid]
  | succ fuel ih =>
    by_cases within : cursor < input.count
    · cases token : input.read cursor with
      | quote kind =>
        by_cases matching : depth == 0 && kind == delimiter
        · simp [scanBody, within, token, matching]
          omega
        · have nested := ih (cursor + 1) depth interpolations (by omega)
          have step :
              scanBody input delimiter cursor depth interpolations (fuel + 1) =
                scanBody input delimiter (cursor + 1) depth interpolations fuel := by
            simp [scanBody, within, token, matching]
          rw [step]
          constructor
          · omega
          · exact nested.2
      | templateExpressionStart =>
        let nextInterpolations :=
          if depth == 0 then { interpolations with expression := true } else interpolations
        have nested := ih (cursor + 1) (depth + 1) nextInterpolations (by omega)
        have step :
            scanBody input delimiter cursor depth interpolations (fuel + 1) =
              scanBody input delimiter (cursor + 1) (depth + 1) nextInterpolations fuel := by
          simp [scanBody, within, token, nextInterpolations]
        rw [step]
        constructor
        · omega
        · exact nested.2
      | templateExpressionEnd =>
        let nextDepth := if depth == 0 then 0 else depth - 1
        have nested := ih (cursor + 1) nextDepth interpolations (by omega)
        have step :
            scanBody input delimiter cursor depth interpolations (fuel + 1) =
              scanBody input delimiter (cursor + 1) nextDepth interpolations fuel := by
          simp [scanBody, within, token, nextDepth]
        rw [step]
        constructor
        · omega
        · exact nested.2
      | templateSimpleNameStart =>
        let nextInterpolations :=
          if depth == 0 then { interpolations with simpleName := true } else interpolations
        have nested := ih (cursor + 1) depth nextInterpolations (by omega)
        have step :
            scanBody input delimiter cursor depth interpolations (fuel + 1) =
              scanBody input delimiter (cursor + 1) depth nextInterpolations fuel := by
          simp [scanBody, within, token, nextInterpolations]
        rw [step]
        constructor
        · omega
        · exact nested.2
      | eof =>
        simp [scanBody, within, token]
        omega
      | other =>
        have nested := ih (cursor + 1) depth interpolations (by omega)
        rcases nested with ⟨lower, upper⟩
        simp [scanBody, within, token]
        exact ⟨by omega, upper⟩
    · have atEnd : cursor = input.count := by omega
      simp [scanBody, within, atEnd]

theorem scanFuelDoesNotExhaust
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations)
    (valid : cursor ≤ input.count)
    (enough : input.count - cursor + 1 ≤ fuel) :
    (scanBody input delimiter cursor depth interpolations fuel).stop ≠ .fuelExhausted := by
  induction fuel generalizing cursor depth interpolations with
  | zero => omega
  | succ fuel ih =>
    by_cases within : cursor < input.count
    · cases token : input.read cursor with
      | quote kind =>
        by_cases matching : depth == 0 && kind == delimiter
        · simp [scanBody, within, token, matching]
        · have nested := ih (cursor + 1) depth interpolations (by omega) (by omega)
          simpa [scanBody, within, token, matching] using nested
      | templateExpressionStart =>
        let nextInterpolations :=
          if depth == 0 then { interpolations with expression := true } else interpolations
        have nested := ih (cursor + 1) (depth + 1) nextInterpolations (by omega) (by omega)
        simpa [scanBody, within, token, nextInterpolations] using nested
      | templateExpressionEnd =>
        let nextDepth := if depth == 0 then 0 else depth - 1
        have nested := ih (cursor + 1) nextDepth interpolations (by omega) (by omega)
        simpa [scanBody, within, token, nextDepth] using nested
      | templateSimpleNameStart =>
        let nextInterpolations :=
          if depth == 0 then { interpolations with simpleName := true } else interpolations
        have nested := ih (cursor + 1) depth nextInterpolations (by omega) (by omega)
        simpa [scanBody, within, token, nextInterpolations] using nested
      | eof =>
        by_cases zero : depth = 0
        · simp [scanBody, within, token, zero]
        · simp [scanBody, within, token, zero]
      | other =>
        have nested := ih (cursor + 1) depth interpolations (by omega) (by omega)
        simpa [scanBody, within, token] using nested
    · by_cases zero : depth = 0
      · simp [scanBody, within, zero]
      · simp [scanBody, within, zero]

end ParserProofs.StringLiteralScan
