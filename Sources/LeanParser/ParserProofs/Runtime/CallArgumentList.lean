import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace TypeArguments.FFI

inductive CallArgumentListAction where
  | stop | parseArgument | consumeComma | reportEmptyAndContinue | reportEmptyAndStop | reportSeparator
  deriving DecidableEq

def beginCallArgumentList (kind : Kind) : CallArgumentListAction :=
  if kind == .closeParen then .stop else .parseArgument

def finishCallArgument (kind : Kind) (parsed advanced diagnosed : Bool) : CallArgumentListAction :=
  let missing := !parsed && (kind == .comma || advanced)
  if kind == .comma then
    if missing && !diagnosed then .reportEmptyAndContinue else .consumeComma
  else if missing then
    if diagnosed then .stop else .reportEmptyAndStop
  else if kind == .closeParen || kind == .nonToken then .stop
  else .reportSeparator

def CallArgumentListAction.consumesComma : CallArgumentListAction → Bool
  | .consumeComma | .reportEmptyAndContinue => true
  | _ => false

theorem emptyCallArgumentBeforeCommaIsDiagnosed :
    finishCallArgument .comma false advanced false = .reportEmptyAndContinue := by
  simp [finishCallArgument]

theorem existingCallArgumentDiagnosticIsPreserved :
    finishCallArgument .comma false advanced true = .consumeComma := by
  simp [finishCallArgument]

theorem trailingCallArgumentCommaIsAccepted :
    finishCallArgument .comma true advanced diagnosed = .consumeComma ∧
      finishCallArgument .closeParen false false diagnosed = .stop := by
  simp [finishCallArgument]

theorem emptyCallArgumentListLeavesCloseParen :
    beginCallArgumentList .closeParen = .stop := by
  simp [beginCallArgumentList]

theorem callArgumentListConsumesOnlyComma :
    (finishCallArgument kind parsed advanced diagnosed).consumesComma = true ↔ kind = .comma := by
  by_cases comma : kind = .comma
  · subst kind
    simp only [finishCallArgument, beq_self_eq_true, ↓reduceIte]
    split <;> simp [CallArgumentListAction.consumesComma]
  · simp only [finishCallArgument, comma, beq_iff_eq, ↓reduceIte, iff_false]
    split
    · split <;> simp [CallArgumentListAction.consumesComma]
    · split <;> simp [CallArgumentListAction.consumesComma]

theorem callArgumentListLeavesCloseParen :
    (finishCallArgument .closeParen parsed advanced diagnosed).consumesComma = false := by
  by_cases consumes : (finishCallArgument .closeParen parsed advanced diagnosed).consumesComma = true
  · simp [callArgumentListConsumesOnlyComma] at consumes
  · simp_all

def CallArgumentListAction.code : CallArgumentListAction → Nat
  | .stop => 0
  | .parseArgument => 1
  | .consumeComma => 2
  | .reportEmptyAndContinue => 3
  | .reportEmptyAndStop => 4
  | .reportSeparator => 5

end TypeArguments.FFI
