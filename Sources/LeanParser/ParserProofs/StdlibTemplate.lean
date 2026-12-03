/-!
# Bundled stdlib template expansion plan (KUU-4948)

Models the directive state machine of `BundledStdlibTemplate.expand`. The
host pre-parses each physical line into a fixed-size record (strings are
interned host-side), the Lean scan validates the section transitions and
conditional structure, and returns the first error or the expansion plan:
per-line roles (header / body / skipped) plus the condition snapshot of each
body line. File/type ordering and text stamping stay in the host.

Line classes: 0 content, 1 file, 2 header, 3 body, 4 only, 5 except,
6 else, 7 end, 8 note, 9 emptyDirective, 10 unknownDirective.

Per-line record: `cls`, `types` (type bit positions, up to 8), `typeCount`,
`flags` — bit0: badPlaceholder, bit1: prologueTolerated (empty or comment),
bit2: nameInvalid (file directive: missing/duplicate/slashed name or no
type arguments).
-/

namespace ParserProofs

structure STLine where
  cls : Nat
  typeCount : Nat
  types : Array Nat
  flags : Nat
  deriving Repr

inductive STSection where
  | prologue | header | body
  deriving Repr, DecidableEq

structure STCond where
  typeMask : Nat
  keepsListed : Bool
  hasElse : Bool
  deriving Repr

structure STState where
  sect : STSection
  sawFile : Bool
  knownMask : Nat
  openCond : Option STCond
  /-- per-line roles, reversed: 0 skipped, 1 header, 2 body -/
  roles : List Nat
  /-- per-line condition snapshots for body lines, reversed: (mask, keeps) -/
  conds : List (Nat × Nat)
  deriving Repr

inductive STError where
  | eofMissingSections
  | eofUnterminated
  | at (line : Nat) (reason : Nat)
  deriving Repr, DecidableEq

/-- reason codes: 1 unknown placeholder, 2 expected directive before header,
    3 empty directive, 4 bad file usage, 5 header/body before file,
    6 nested conditional, 7 unknown types in only/except,
    8 unexpected else, 9 unexpected end, 10 unexpected directive -/

def STLine.flag (l : STLine) (bit : Nat) : Bool := l.flags &&& bit != 0

def typeMaskOf (l : STLine) : Nat :=
  l.types.foldl (fun acc pos => acc ||| (1 <<< pos)) 0

/-- One line step. Returns updated state or an error. -/
def stStep (st : STState) (l : STLine) (line : Nat) : STState ⊕ STError :=
  if l.cls == 0 then
    -- content line
    match st.sect with
    | .header =>
      .inl { st with roles := 1 :: st.roles, conds := (0, 0) :: st.conds }
    | .body =>
      if l.flag 1 then .inr (.at line 1)
      else
        let (m, k) := match st.openCond with
          | none => (0, 0)
          | some c => (c.typeMask, if c.keepsListed then 1 else 0)
        .inl { st with roles := 2 :: st.roles, conds := (m, k) :: st.conds }
    | .prologue =>
      if l.flag 2 then .inl { st with roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
      else .inr (.at line 2)
  else if l.cls == 9 then .inr (.at line 3)
  else if l.cls == 10 then .inr (.at line 10)
  else if l.cls == 8 then
    -- note: tolerated everywhere
    .inl { st with roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
  else if l.cls == 1 then
    -- file: prologue only, usage validated host-side into flags bit2
    if st.sect != .prologue then .inr (.at line 10)
    else if l.flag 8 then .inr (.at line 13)
    else if l.flag 4 || l.typeCount == 0 then .inr (.at line 4)
    else .inl { st with
      sawFile := true
      knownMask := st.knownMask ||| typeMaskOf l
      roles := 0 :: st.roles
      conds := (0, 0) :: st.conds }
  else if l.cls == 2 || l.cls == 3 then
    -- header / body transitions
    let target := if l.cls == 2 then STSection.header else STSection.body
    let allowed := match st.sect, l.cls with
      | .prologue, _ => true
      | .header, 3 => true
      | _, _ => false
    if !allowed then .inr (.at line 10)
    else if !st.sawFile then .inr (.at line 5)
    else .inl { st with sect := target, roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
  else if l.cls == 4 || l.cls == 5 then
    if st.sect != .body then .inr (.at line 10)
    else if st.openCond.isSome then .inr (.at line 6)
    else if l.typeCount == 0 || l.types.any (fun pos => st.knownMask &&& (1 <<< pos) == 0) then .inr (.at line 7)
    else .inl { st with
      openCond := some ⟨typeMaskOf l, l.cls == 4, false⟩
      roles := 0 :: st.roles
      conds := (0, 0) :: st.conds }
  else if l.cls == 6 then
    if st.sect != .body then .inr (.at line 10)
    else match st.openCond with
      | none => .inr (.at line 8)
      | some c =>
        if c.hasElse then .inr (.at line 8)
        else
          let c' : STCond := { c with keepsListed := !c.keepsListed, hasElse := true }
          .inl { st with openCond := some c', roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
  else if l.cls == 7 then
    if st.sect != .body then .inr (.at line 10)
    else if st.openCond.isNone then .inr (.at line 9)
    else .inl { st with openCond := none, roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
  else .inr (.at line 10)

def stScanAux : List STLine → Nat → STState → STState ⊕ STError
  | [], _, st => .inl st
  | l :: rest, line, st =>
    match stStep st l line with
    | .inr e => .inr e
    | .inl st' => stScanAux rest (line + 1) st'

structure STPlan where
  roles : List Nat
  conds : List (Nat × Nat)
  deriving Repr, DecidableEq

def stScan (lines : List STLine) : STPlan ⊕ STError :=
  match stScanAux lines 1 ⟨.prologue, false, 0, none, [], []⟩ with
  | .inr e => .inr e
  | .inl st =>
    if st.sect != .body then .inr .eofMissingSections
    else if st.openCond.isSome then .inr .eofUnterminated
    else .inl ⟨st.roles.reverse, st.conds.reverse⟩

end ParserProofs
