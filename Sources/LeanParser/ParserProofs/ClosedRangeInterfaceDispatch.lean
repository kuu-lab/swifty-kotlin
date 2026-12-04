set_option warningAsError true

namespace ParserProofs.ClosedRangeInterfaceDispatch

structure ScanInput where
  member : UInt8
  expressionRange : Bool
  symbolRange : Bool
  openFloatingRange : Bool
  nominalOpenEndRange : Bool
  nominalElement : UInt64
  expressionElement : UInt64
  symbolElement : UInt64
  closedElement : UInt64
  nonNullClosedElement : UInt64
  runtimeRange : Bool
  hasCallee : Bool
  openEndRangeProperty : Bool
  nonNullParameter : UInt64
  primitiveParameter : Bool
  extensionReceiver : Bool
  nominalMember : Bool
  sourceBackedCallee : Bool
  floatType : UInt64
  doubleType : UInt64
  ulongType : UInt64

inductive Member where
  | start | endInclusive | endExclusive | contains | isEmpty | lessThanOrEquals
  deriving DecidableEq

inductive Dispatch where
  | floatStart | floatEnd | floatContains | floatIsEmpty | floatLessThanOrEquals
  | doubleStart | doubleEnd | doubleContains | doubleIsEmpty | doubleLessThanOrEquals
  | rangeContains | rangeIsEmpty
  deriving DecidableEq

-- Type handles are opaque. A zero handle represents an absent type, including a star projection.
private def nominalOpenElement (input : ScanInput) : UInt64 :=
  if (input.expressionRange || input.symbolRange) && input.nominalOpenEndRange then
    input.nominalElement
  else 0

private def floatingElement (input : ScanInput) : UInt64 :=
  if input.expressionElement != 0 then input.expressionElement
  else if input.symbolElement != 0 then input.symbolElement
  else nominalOpenElement input

private def canReadExclusiveEnd (input : ScanInput) : Bool :=
  if input.hasCallee then input.openEndRangeProperty
  else input.openFloatingRange || nominalOpenElement input != 0

private def floatingDispatch (input : ScanInput) (member : Member) (element : UInt64)
    (isFloat : Bool) : Option Dispatch :=
  match member with
  | .start => some (if isFloat then .floatStart else .doubleStart)
  | .endInclusive => some (if isFloat then .floatEnd else .doubleEnd)
  | .endExclusive =>
    if canReadExclusiveEnd input then
      some (if isFloat then .floatEnd else .doubleEnd)
    else none
  | .contains =>
    if input.hasCallee && input.primitiveParameter && input.nonNullParameter != element &&
        input.nonNullParameter != (if isFloat then input.doubleType else input.floatType) then
      none
    else some (if isFloat then .floatContains else .doubleContains)
  | .isEmpty => some (if isFloat then .floatIsEmpty else .doubleIsEmpty)
  | .lessThanOrEquals => some (if isFloat then .floatLessThanOrEquals else .doubleLessThanOrEquals)

private def useSourceContains (input : ScanInput) : Bool :=
  input.hasCallee && input.extensionReceiver && !input.nominalMember && input.sourceBackedCallee &&
    input.nonNullParameter != 0 && input.nonNullParameter != input.nonNullClosedElement

private def closedDispatch (input : ScanInput) (member : Member) : Option Dispatch :=
  if !input.runtimeRange || input.closedElement == 0 || input.closedElement == input.ulongType then
    none
  else
    match member with
    | .contains => if useSourceContains input then none else some .rangeContains
    | .isEmpty => some .rangeIsEmpty
    | _ => none

def select (input : ScanInput) (member : Member) : Option Dispatch :=
  let element := floatingElement input
  if element == 0 then closedDispatch input member
  else if element == input.floatType then floatingDispatch input member element true
  else if element == input.doubleType then floatingDispatch input member element false
  else closedDispatch input member

theorem untracked_nominal_open_range (input : ScanInput)
    (expr : input.expressionRange = false) (symbol : input.symbolRange = false) :
    nominalOpenElement input = 0 := by
  simp [nominalOpenElement, expr, symbol]

theorem closed_star_projection (input : ScanInput) (member : Member)
    (star : input.closedElement = 0) : closedDispatch input member = none := by
  simp [closedDispatch, star]

theorem selected_exclusive_end_requires_open_owner (input : ScanInput) (element : UInt64)
    (isFloat : Bool) (chosen : input.hasCallee = true)
    (owner : input.openEndRangeProperty = false) :
    floatingDispatch input .endExclusive element isFloat = none := by
  simp [floatingDispatch, canReadExclusiveEnd, chosen, owner]

end ParserProofs.ClosedRangeInterfaceDispatch
