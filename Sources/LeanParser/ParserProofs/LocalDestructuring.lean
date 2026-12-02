set_option warningAsError true

namespace ParserProofs.LocalDestructuring

inductive Kind where
  | other | missing | name | discard | valKeyword | varKeyword | comma | assign
  | openParen | closeParen | openBracket | closeBracket | openBrace | closeBrace
  | openAngle | closeAngle
  deriving DecidableEq, Repr

structure Input where
  count : Nat
  read : Nat → Kind

def firstWhere (read : Nat → Kind) (predicate : Kind → Bool) (index : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
      if predicate (read index) then some index else firstWhere read predicate (index + 1) fuel

-- The outer scan counts only the opening delimiter's own kind. Other delimiters
-- can occur in incomplete input without preventing that outer close.
def outerClose (read : Nat → Kind) (opening closing : Kind) (index nested : Nat) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
      if read index == closing then
        if nested == 0 then some index else outerClose read opening closing (index + 1) (nested - 1) fuel
      else
        let nested := if read index == opening then nested + 1 else nested
        outerClose read opening closing (index + 1) nested fuel

inductive BeforeOuterClose (read : Nat → Kind) (opening closing : Kind) :
    Nat → Nat → Nat → Nat → Prop where
  | empty : BeforeOuterClose read opening closing index nested nested 0
  | next (continues : read index ≠ closing ∨ nested ≠ 0)
      (rest : BeforeOuterClose read opening closing (index + 1)
        (if read index == closing then nested - 1
          else if read index == opening then nested + 1 else nested) final steps) :
      BeforeOuterClose read opening closing index nested final (steps + 1)

theorem outerClosePassesPrefix {read : Nat → Kind}
    (path : BeforeOuterClose read opening closing index nested final steps) :
    outerClose read opening closing index nested (steps + fuel) =
      outerClose read opening closing (index + steps) final fuel := by
  induction path with
  | empty => simp
  | @next index nested final steps continues rest ih =>
    have stepCount : steps + 1 + fuel = (steps + fuel) + 1 := by omega
    have cursor : index + (steps + 1) = (index + 1) + steps := by omega
    rw [stepCount, cursor]
    by_cases matching : read index = closing
    · have nonzero : nested ≠ 0 := continues.resolve_left (fun h => h matching)
      simpa [outerClose, matching, nonzero] using ih
    · simpa [outerClose, matching] using ih

theorem outerCloseStopsAtMatch {read : Nat → Kind}
    (path : BeforeOuterClose read opening closing index nested 0 steps)
    (matching : read (index + steps) = closing) :
    outerClose read opening closing index nested (steps + (fuel + 1)) = some (index + steps) := by
  rw [outerClosePassesPrefix path]
  simp [outerClose, matching]

theorem outerCloseRejectsUnclosed {read : Nat → Kind}
    (path : BeforeOuterClose read opening closing index nested final available) :
    outerClose read opening closing index nested available = none := by
  simpa [outerClose] using (outerClosePassesPrefix (fuel := 0) path)

structure Depth where
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  angle : Nat := 0
  deriving DecidableEq

def Depth.track (depth : Depth) : Kind → Depth
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | _ => depth

def atSeparator (depth : Depth) (kind separator : Kind) : Bool :=
  depth == {} && kind == separator

theorem separatorRequiresTopLevel : atSeparator depth kind separator = true ↔
    depth = {} ∧ kind = separator := by
  simp [atSeparator]

def firstTopLevel (read : Nat → Kind) (separator : Kind) (index : Nat) (depth : Depth) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
      let kind := read index
      if atSeparator depth kind separator then some index
      else firstTopLevel read separator (index + 1) (depth.track kind) fuel

theorem firstTopLevelPassesNestedAssignment {read : Nat → Kind} {depth : Depth}
    (nested : depth ≠ {}) (assignment : read index = .assign) :
    firstTopLevel read .assign index depth (fuel + 1) =
      firstTopLevel read .assign (index + 1) depth fuel := by
  simp [firstTopLevel, atSeparator, assignment, nested, Depth.track]

structure Segment where
  start : Nat
  stop : Nat
  deriving DecidableEq, Repr

def pushSegment (start stop : Nat) (segments : List Segment) : List Segment :=
  if start < stop then ⟨start, stop⟩ :: segments else segments

def splitEntries (read : Nat → Kind) (start index : Nat) (depth : Depth) (segments : List Segment) :
    Nat → List Segment
  | 0 => (pushSegment start index segments).reverse
  | fuel + 1 =>
      let kind := read index
      if atSeparator depth kind .comma then
        splitEntries read (index + 1) (index + 1) {} (pushSegment start index segments) fuel
      else splitEntries read start (index + 1) (depth.track kind) segments fuel

theorem pushSegmentAppend (start stop : Nat) (segments earlier : List Segment) :
    pushSegment start stop (segments ++ earlier) = pushSegment start stop segments ++ earlier := by
  by_cases nonempty : start < stop <;> simp [pushSegment, nonempty]

theorem splitPreservesCompletedSegments (read : Nat → Kind) (start index : Nat) (depth : Depth)
    (segments earlier : List Segment) (fuel : Nat) :
    splitEntries read start index depth (segments ++ earlier) fuel =
      earlier.reverse ++ splitEntries read start index depth segments fuel := by
  induction fuel generalizing start index depth segments with
  | zero => simp [splitEntries, pushSegmentAppend]
  | succ fuel ih =>
    by_cases separator : atSeparator depth (read index) .comma
    · simp [splitEntries, separator, pushSegmentAppend, ih]
    · simp [splitEntries, separator, ih]

theorem splitKeepsEntriesOnEitherSideOfComma {read : Nat → Kind} (comma : read index = .comma) :
    splitEntries read start index {} [] (fuel + 1) =
      pushSegment start index [] ++ splitEntries read (index + 1) (index + 1) {} [] fuel := by
  have order := splitPreservesCompletedSegments read (index + 1) (index + 1) {}
    [] (pushSegment start index []) fuel
  have reverseSingle : (pushSegment start index []).reverse = pushSegment start index [] := by
    by_cases nonempty : start < index <;> simp [pushSegment, nonempty]
  simpa [splitEntries, atSeparator, comma, reverseSingle] using order

theorem splitSkipsRepeatedCommas {read : Nat → Kind}
    (commas : ∀ offset < count, read (index + offset) = .comma) :
    splitEntries read index index {} segments (count + fuel) =
      splitEntries read (index + count) (index + count) {} segments fuel := by
  induction count generalizing index with
  | zero => simp
  | succ count ih =>
    have first : read index = .comma := by simpa using commas 0 (by omega)
    have tail : ∀ offset < count, read (index + 1 + offset) = .comma := by
      intro offset h
      rw [Nat.add_assoc, Nat.add_comm 1 offset]
      exact commas (offset + 1) (by omega)
    have splitFuel : count + 1 + fuel = (count + fuel) + 1 := by omega
    rw [splitFuel]
    simpa [splitEntries, atSeparator, pushSegment, first, Nat.add_assoc, Nat.add_comm 1 count] using ih tail

inductive Binding where
  | existing | immutable | mutable
  deriving DecidableEq, Repr

structure Entry where
  name : Option Nat
  property : Option Nat
  binding : Binding
  deriving DecidableEq, Repr

-- An accepted discard occupies an entry but carries no name index. A token
-- outside the name policy rejects that entry. `val` and `var` are also names
-- when they are not being used as a binding prefix.
def nameAt (read : Nat → Kind) (index : Nat) : Option (Option Nat) :=
  match read index with
  | .discard => some none
  | .name | .valKeyword | .varKeyword => some (some index)
  | _ => none

theorem discardOccupiesSlot {read : Nat → Kind} (discard : read index = .discard) :
    nameAt read index = some none := by
  simp [nameAt, discard]

def readEntry (read : Nat → Kind) (allowsFullForm : Bool) (segment : Segment) : Option Entry := do
  let start := segment.start
  let stop := segment.stop
  let (nameIndex, binding) :=
    if allowsFullForm && start + 1 < stop then
      match read start with
      | .valKeyword => (start + 1, .immutable)
      | .varKeyword => (start + 1, .mutable)
      | _ => (start, .existing)
    else (start, .existing)
  guard (nameIndex < stop)
  let name ← nameAt read nameIndex
  let property := (firstTopLevel read .assign (nameIndex + 1) {} (stop - (nameIndex + 1))).bind fun assign =>
    if assign + 1 < stop then (nameAt read (assign + 1)).join else none
  return ⟨name, property, binding⟩

theorem positionalEntryUsesImmediateAlias {read : Nat → Kind}
    (nameWithin : start < stop) (nameFound : nameAt read start = some name)
    (assignment : firstTopLevel read .assign (start + 1) {} (stop - (start + 1)) = some assign) :
    readEntry read false ⟨start, stop⟩ = some ⟨name,
      if assign + 1 < stop then (nameAt read (assign + 1)).join else none, .existing⟩ := by
  simp [readEntry, nameWithin, nameFound, assignment, guard]

def entriesFrom (read : Nat → Kind) (allowsFullForm : Bool) (segments : List Segment) : List Entry :=
  segments.filterMap (readEntry read allowsFullForm)

theorem entriesPreserveSourceOrder {read : Nat → Kind} :
    entriesFrom read fullForm (earlier ++ later) = entriesFrom read fullForm earlier ++ entriesFrom read fullForm later := by
  simp [entriesFrom]

def compatibleEntries : List Entry → Bool
  | [] => false
  | first :: rest => rest.all fun entry => (entry.binding == .existing) == (first.binding == .existing)

theorem entriesRejectMixedForms {entry first : Entry}
    (different : (entry.binding == .existing) ≠ (first.binding == .existing)) :
    compatibleEntries (first :: (before ++ entry :: after)) = false := by
  simp [compatibleEntries, different]

structure Plan where
  opening : Nat
  closing : Nat
  initializerStart : Nat
  entries : List Entry
  deriving DecidableEq, Repr

def scan (input : Input) (afterKeyword : Nat) (bareFullForm : Bool) : Option Plan := do
  let read := input.read
  let opening ← firstWhere read (· != .missing) afterKeyword (input.count - afterKeyword)
  let openingKind := read opening
  let closingKind ← match openingKind with
    | .openParen => some Kind.closeParen
    | .openBracket => some Kind.closeBracket
    | _ => none
  let inner := opening + 1
  let closing ← outerClose read openingKind closingKind inner 0 (input.count - inner)
  let segments := splitEntries read inner inner {} [] (closing - inner)
  let entries := entriesFrom read (openingKind == .openBracket || bareFullForm) segments
  guard (compatibleEntries entries)
  let afterClose := closing + 1
  let assignment ← firstWhere read (· == .assign) afterClose (input.count - afterClose)
  return ⟨opening, closing, assignment + 1, entries⟩

end ParserProofs.LocalDestructuring
