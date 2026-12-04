set_option warningAsError true

namespace ParserProofs.DeprecationSeverity

def severityNone : Nat := 0
def severityWarning : Nat := 1
def severityError : Nat := 2
def severityHidden : Nat := 3

def levelWarning : Nat := 0
def levelError : Nat := 1
def levelHidden : Nat := 2

def warningBit : Nat := 1
def errorBit : Nat := 2
def hiddenBit : Nat := 4

def hasBit (bits bit : Nat) : Bool := bits / bit % 2 == 1

def thresholdSeverity (apiVersion present warningSince errorSince hiddenSince : Nat) : Nat :=
  if hasBit present hiddenBit && apiVersion >= hiddenSince then severityHidden
  else if hasBit present errorBit && apiVersion >= errorSince then severityError
  else if hasBit present warningBit && apiVersion >= warningSince then severityWarning
  else if present != 0 then severityNone
  else severityWarning

def chooseSeverity (apiVersion explicitLevel present warningSince errorSince hiddenSince : Nat) : Nat :=
  if explicitLevel == levelError then severityError
  else if explicitLevel == levelHidden then severityHidden
  else thresholdSeverity apiVersion present warningSince errorSince hiddenSince

theorem explicit_levels_win_instance :
    chooseSeverity 2004000 levelError 7 2005000 2003000 2002000 = severityError ∧
    chooseSeverity 2004000 levelHidden 0 0 0 0 = severityHidden := by native_decide

theorem reached_threshold_priority_is_hidden_error_warning_instance :
    chooseSeverity 2004000 levelWarning 7 2004000 2003000 2002000 = severityHidden ∧
    chooseSeverity 2004000 levelWarning 3 2004000 2003000 0 = severityError ∧
    chooseSeverity 2004000 levelWarning 1 2004000 0 0 = severityWarning := by native_decide

theorem unreached_and_absent_thresholds_are_distinct_instance :
    chooseSeverity 2004000 levelWarning 1 2005000 0 0 = severityNone ∧
    chooseSeverity 2004000 levelWarning 0 0 0 0 = severityWarning := by native_decide

end ParserProofs.DeprecationSeverity
