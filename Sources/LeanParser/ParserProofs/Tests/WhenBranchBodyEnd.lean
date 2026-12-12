import ParserProofs.FrontendControlFlow

namespace ParserProofs

def wbTok (bits : List Nat) : Nat := bits.foldl (fun acc bit => acc + 2 ^ bit) 0

def wbPlain : Nat := 0
def wbSemiTok : Nat := wbTok [8]
def wbRParenTok : Nat := wbTok [1]
def wbLParenTok : Nat := wbTok [0]
def wbArrowTok : Nat := wbTok [9, 28, 43]
def wbElseNLTok : Nat := wbTok [30, 38]
def wbIfTok : Nat := wbTok [31, 45]
def wbIdentifierTok : Nat := wbTok [29, 35, 44]
def wbPlusTok : Nat := wbTok [22, 27, 28, 43]
def wbLessTok : Nat := wbTok [11, 27, 28, 43]
def wbGreaterTok : Nat := wbTok [12, 27, 43]
def wbAsTok : Nat := wbTok [34, 43]
def wbDownToTok : Nat := wbTok [29, 35, 36, 44]

-- Immediate delimiters stop before consumption.
#eval decide (wbScanBodyEnd [wbSemiTok, wbIdentifierTok] = 0)
#eval decide (wbScanBodyEnd [wbTok [5], wbIdentifierTok] = 0)

-- Nested semicolons are hidden by parentheses; the later top-level one stops.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbLParenTok, wbSemiTok, wbRParenTok, wbSemiTok] = 4)

-- A newline-leading `else ->` starts the next branch after an expression end.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbArrowTok] = 1)

-- An operator cannot end the previous expression, so the same candidate is skipped.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbPlusTok, wbElseNLTok, wbArrowTok] = 4)

-- Guarded catch-all headers are recognized before stopping.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbIfTok, wbIdentifierTok, wbArrowTok] = 1)

-- A closing type argument after `as` can end an expression, unlike a comparison `>`.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbAsTok, wbIdentifierTok, wbLessTok,
  wbIdentifierTok, wbGreaterTok, wbElseNLTok, wbArrowTok] = 6)
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbGreaterTok, wbElseNLTok, wbArrowTok] = 4)

-- `downTo` at the body start and after a receiver follow the legacy parity rule.
#eval decide (wbScanBodyEnd [wbDownToTok, wbElseNLTok, wbArrowTok] = 1)
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbDownToTok, wbElseNLTok, wbArrowTok] = 4)

theorem wb_stop_position_instance :
    wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbArrowTok] = 1 := by
  native_decide

theorem wb_operator_continuation_instance :
    wbScanBodyEnd [wbIdentifierTok, wbPlusTok, wbElseNLTok, wbArrowTok] = 4 := by
  native_decide

theorem wb_progress_instance :
    1 ≤ wbScanBodyEnd [wbIdentifierTok, wbSemiTok] := by
  native_decide

theorem wb_bounded_instance :
    wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbArrowTok] ≤ 3 := by
  native_decide

end ParserProofs
