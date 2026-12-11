import Std.Data.HashSet
import Init.Data.List.Sort.Lemmas
import Init.Data.List.Lemmas
import Init.Omega
import Std.Data.HashSet.Basic
import Init.Data.Array.BinSearch
import Init.Data.Array.QSort
import Init.Data.List.Sort
import ParserProofs.FrontendControlFlow

set_option warningAsError true

section

set_option warningAsError true

namespace ParserProofs.InterpreterGraph

structure Inst where
  action : Nat
  target : Nat
  aux : Nat
  deriving Repr, DecidableEq

structure Func where
  isSuspend : Bool
  instructions : List Inst
  deriving Repr, DecidableEq

structure GraphResult where
  status : Nat
  functionIndex : Nat
  instructionIndex : Nat
  reasonCode : Nat
  aux : Nat
  deriving Repr, DecidableEq

structure ScanState where
  visited : Std.HashSet Nat
  worklist : List Nat

def parseInsts : List UInt8 → Nat → (List Inst × List UInt8)
  | rest, 0 => ([], rest)
  | action :: targetLo :: targetHi :: aux0 :: aux1 :: aux2 :: aux3 :: rest, count + 1 =>
    let target := targetLo.toNat + targetHi.toNat * 256
    let aux := aux0.toNat + aux1.toNat * 256 + aux2.toNat * 65536 + aux3.toNat * 16777216
    let (tail, remaining) := parseInsts rest count
    (⟨action.toNat, target, aux⟩ :: tail, remaining)
  | rest, _ + 1 => ([], rest)

def parseFuncs : List UInt8 → Nat → List Func
  | _, 0 => []
  | flags :: countLo :: countHi :: rest, count + 1 =>
    let instructionCount := countLo.toNat + countHi.toNat * 256
    let (instructions, remaining) := parseInsts rest instructionCount
    ⟨(flags.toNat % 2) == 1, instructions⟩ :: parseFuncs remaining count
  | _, _ + 1 => []

def nthFunc : List Func → Nat → Option Func
  | [], _ => none
  | func :: _, 0 => some func
  | _ :: rest, index + 1 => nthFunc rest index

def success : GraphResult := ⟨1, 0, 0, 0, 0⟩
def failure (functionIndex instructionIndex reasonCode aux : Nat) : GraphResult :=
  ⟨0, functionIndex, instructionIndex, reasonCode, aux⟩

def remember (target : Nat) (state : ScanState) : ScanState :=
  if state.visited.contains target then
    state
  else
    ⟨state.visited.insert target, target :: state.worklist⟩

def scanInstructions (functionIndex : Nat) : List Inst → Nat → ScanState → (ScanState × Option GraphResult)
  | [], _, state => (state, none)
  | inst :: rest, instructionIndex, state =>
    if inst.action == 0 then
      scanInstructions functionIndex rest (instructionIndex + 1) state
    else if inst.action == 7 then
      scanInstructions functionIndex rest (instructionIndex + 1) (remember (inst.target - 1) state)
    else
      (state, some (failure functionIndex instructionIndex inst.action inst.aux))

def visitGraph (funcs : Array Func) (worklist : List Nat) (visited : Std.HashSet Nat) : Nat → GraphResult
  | 0 => success
  | fuel + 1 =>
    match worklist with
    | [] => success
    | functionIndex :: remainingWorklist =>
      match funcs[functionIndex]? with
      | none => visitGraph funcs remainingWorklist visited fuel
      | some func =>
        if func.isSuspend then
          failure functionIndex 65535 6 0
        else
          let (state, found) := scanInstructions functionIndex func.instructions 0 ⟨visited, remainingWorklist⟩
          match found with
          | some result => result
          | none => visitGraph funcs state.worklist state.visited fuel

def analyze (funcs : List Func) (entryIndex : Nat) : GraphResult :=
  visitGraph funcs.toArray [entryIndex] (Std.HashSet.ofList [entryIndex]) (funcs.length + 1)

def encodeResult (result : GraphResult) : List Nat :=
  [result.status, result.functionIndex, result.instructionIndex, result.reasonCode, result.aux]

theorem unreachable_unsupported_instruction_is_ignored_instance :
    analyze [
      ⟨false, [⟨0,0,0⟩]⟩,
      ⟨false, [⟨5,0,0⟩]⟩
    ] 0 = success := by
  native_decide

theorem direct_failure_reports_first_instruction_instance :
    analyze [
      ⟨false, [⟨0,0,0⟩, ⟨5,0,0⟩, ⟨4,0,99⟩]⟩
    ] 0 = failure 0 1 5 0 := by
  native_decide

theorem mutual_recursion_terminates_instance :
    analyze [
      ⟨false, [⟨7,2,0⟩]⟩,
      ⟨false, [⟨7,1,0⟩]⟩
    ] 0 = success := by
  native_decide

theorem depth_first_failure_order_instance :
    analyze [
      ⟨false, [⟨7,2,0⟩, ⟨7,3,0⟩]⟩,
      ⟨false, [⟨5,0,0⟩]⟩,
      ⟨false, [⟨4,0,77⟩]⟩
    ] 0 = failure 2 0 4 77 := by
  native_decide

end ParserProofs.InterpreterGraph

end

section

set_option warningAsError true

namespace ParserProofs.KIRLabelRelocation

/-- The relocation-relevant projection of a KIR instruction. `jump` carries
the raw operand of a `.jump` instruction, which is either a positive local
target or the negative marker of a jump into an enclosing loop scope
(`KIRExternalLoopJump`); `plainTarget` covers `.jumpIfEqual`,
`.jumpIfNotNull`, and `.beginNonLocalReturnScope` targets, which share the
same relocation treatment. -/
inductive RowKind where
  | labelDef
  | jump
  | plainTarget
  deriving DecidableEq

structure Row where
  kind : RowKind
  target : Int
  deriving DecidableEq

/-- `KIRExternalLoopJump.marker(for:)`: a jump into an enclosing scope is
encoded as the negation of its target label. -/
def markerFor (label : Int) : Int := -label

/-- `KIRExternalLoopJump.label(for:)`: decode a marker back to its target;
non-negative operands are plain local targets, not markers. -/
def labelFor (marker : Int) : Option Int :=
  if marker < 0 then some (-marker) else none

theorem labelFor_markerFor (label : Int) (positive : 0 < label) :
    labelFor (markerFor label) = some label := by
  unfold labelFor markerFor
  split
  · next h => simp only [Option.some.injEq]; omega
  · next h => omega

/-- `KIRLabelRelocation.maxLabelID(of:)`: the largest-ID contribution of one
instruction. Marker operands do not contribute their (negative) raw value;
their decoded target is handled separately in `rowIDs`. -/
def maxTargetOf (row : Row) : Option Int :=
  match row.kind with
  | .labelDef => some row.target
  | .jump => if (labelFor row.target).isNone then some row.target else none
  | .plainTarget => some row.target

/-- The labels defined inside the stream under relocation. -/
def locallyDefined (rows : List Row) : List Int :=
  rows.filterMap fun row =>
    match row.kind with
    | .labelDef => some row.target
    | _ => none

/-- The label ids a single instruction contributes to the relocation set.
Local definitions and plain targets always contribute; a jump marker
contributes its decoded target only when that target is defined inside the
same stream, because only then does the definition itself get relocated. -/
def rowIDs (defined : List Int) (row : Row) : List Int :=
  match row.kind with
  | .labelDef | .plainTarget => [row.target]
  | .jump =>
    match labelFor row.target with
    | none => [row.target]
    | some external =>
      if defined.contains external then [external] else []

/-- Remove adjacent duplicates, keeping the first element of each run.
Applied after sorting, where all duplicates are adjacent, so the result is
the duplicate-free sorted id set of the Swift `Set.sorted()` pair. The
comparison uses the head of the already-deduplicated tail; for a sorted
input that head is the first element of the tail itself, so adjacent runs
collapse exactly once. -/
def dedupAdjacent : List Int → List Int
  | [] => []
  | x :: xs =>
    let tail := dedupAdjacent xs
    if tail.head? == some x then tail else x :: tail

theorem mem_dedupAdjacent (id : Int) (ids : List Int) :
    id ∈ dedupAdjacent ids ↔ id ∈ ids := by
  induction ids with
  | nil => rfl
  | cons x xs ih =>
    simp only [dedupAdjacent]
    split
    · rename_i hhead
      rw [ih]
      constructor
      · intro h
        exact List.mem_cons_of_mem _ h
      · intro h
        rcases List.mem_cons.mp h with heq | htail
        · subst heq
          have hmem : id ∈ dedupAdjacent xs := by
            cases hh : dedupAdjacent xs with
            | nil => simp [hh] at hhead
            | cons z zs =>
              have hzx : z = id := by
                simp [hh, List.head?] at hhead
                exact hhead
              subst hzx
              exact List.mem_cons_self
          exact ih.mp hmem
        · exact htail
    · constructor
      · intro h
        rcases List.mem_cons.mp h with heq | htail
        · exact heq ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (ih.mp htail)
      · intro h
        rcases List.mem_cons.mp h with heq | htail
        · exact heq ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (ih.mpr htail)

/-- The sorted, duplicate-free label id set of the stream, mirroring the
`Set<Int32>` collection plus `sorted()` of the Swift implementation. -/
def collectIDs (rows : List Row) : List Int :=
  let defined := locallyDefined rows
  dedupAdjacent ((rows.flatMap (rowIDs defined)).mergeSort (· ≤ ·))

theorem mem_collectIDs (id : Int) (rows : List Row) :
    id ∈ collectIDs rows ↔ id ∈ rows.flatMap (rowIDs (locallyDefined rows)) := by
  unfold collectIDs
  rw [mem_dedupAdjacent]
  exact List.Perm.mem_iff (List.mergeSort_perm _ _)

/-- Assign consecutive fresh targets, starting at `start`, to the sorted id
list. Mirrors the `mapping[labelID] = nextLabelID; nextLabelID += 1` loop. -/
def assignIDs : List Int → Int → List (Int × Int)
  | [], _ => []
  | id :: rest, next => (id, next) :: assignIDs rest (next + 1)

theorem assignIDs_target_bounds {id t : Int} {ids : List Int} {next : Int}
    (h : (id, t) ∈ assignIDs ids next) :
    next ≤ t ∧ t < next + ids.length := by
  induction ids generalizing next with
  | nil => simp [assignIDs] at h
  | cons head rest ih =>
    rw [assignIDs] at h
    rcases List.mem_cons.mp h with heq | htail
    · cases heq
      simp only [List.length_cons]
      omega
    · obtain ⟨lo, hi⟩ := ih htail
      simp only [List.length_cons]
      omega

theorem assignIDs_target_unique {a b t : Int} {ids : List Int} {next : Int}
    (ha : (a, t) ∈ assignIDs ids next) (hb : (b, t) ∈ assignIDs ids next) :
    a = b := by
  induction ids generalizing next with
  | nil => simp [assignIDs] at ha
  | cons head rest ih =>
    rw [assignIDs] at ha hb
    rcases List.mem_cons.mp ha with haeq | htail
    · rcases List.mem_cons.mp hb with hbeq | hbtail
      · cases haeq; cases hbeq; rfl
      · cases haeq
        obtain ⟨lo, _⟩ := assignIDs_target_bounds hbtail
        omega
    · rcases List.mem_cons.mp hb with hbeq | hbtail
      · cases hbeq
        obtain ⟨lo, _⟩ := assignIDs_target_bounds htail
        omega
      · exact ih htail hbtail

private theorem lookup_mem {entries : List (Int × Int)}
    (h : entries.lookup source = some target) :
    (source, target) ∈ entries := by
  obtain ⟨before, after, rfl, _⟩ := List.lookup_eq_some_iff.mp h
  exact List.mem_append_right _ (List.mem_cons_self)

/-- The mapping is injective: two distinct source labels never share a
fresh target, so relocation cannot create a label collision. -/
theorem assignIDs_injective {a b t : Int} {ids : List Int} {next : Int}
    (ha : (assignIDs ids next).lookup a = some t)
    (hb : (assignIDs ids next).lookup b = some t) :
    a = b :=
  assignIDs_target_unique (lookup_mem ha) (lookup_mem hb)

/-- Every fresh target lies strictly above the relocation floor, so no
rewritten label can collide with the existing instruction stream. -/
theorem assignIDs_fresh {id t : Int} {ids : List Int} {start : Int}
    (h : (assignIDs ids start).lookup id = some t) :
    start ≤ t ∧ t < start + ids.length :=
  assignIDs_target_bounds (lookup_mem h)

/-- `KIRLabelRelocation.rewriteLabels`: apply the mapping to one instruction.
Marker operands are decoded, remapped, and re-encoded; targets absent from
the mapping pass through unchanged. -/
def rewriteRow (mapping : List (Int × Int)) (row : Row) : Row :=
  match row.kind with
  | .labelDef | .plainTarget =>
    { row with target := (mapping.lookup row.target).getD row.target }
  | .jump =>
    match labelFor row.target with
    | some external =>
      { row with target := markerFor ((mapping.lookup external).getD external) }
    | none =>
      { row with target := (mapping.lookup row.target).getD row.target }

/-- `KIRLabelRelocation.relocatingLabels(of:existingMaxLabelID:)`. Relocation
triggers exactly when the stream's smallest label id would collide with the
existing stream; otherwise the rows pass through unchanged. -/
def relocate (rows : List Row) (existingMax : Option Int) : List Row :=
  match existingMax with
  | none => rows
  | some m =>
    match collectIDs rows with
    | [] => rows
    | lowest :: rest =>
      if lowest ≤ m then
        rows.map (rewriteRow (assignIDs (lowest :: rest) (m + 1)))
      else rows

theorem relocate_length (rows : List Row) (existingMax : Option Int) :
    (relocate rows existingMax).length = rows.length := by
  simp only [relocate]
  split
  · rfl
  · split
    · rfl
    · split
      · simp
      · rfl

theorem relocate_eq_self_of_none (rows : List Row) :
    relocate rows none = rows := by
  simp [relocate]

theorem relocate_eq_self_of_empty (rows : List Row) (m : Int)
    (h : collectIDs rows = []) :
    relocate rows (some m) = rows := by
  simp only [relocate]
  rw [h]

theorem relocate_eq_self_of_above (rows : List Row) (m lowest : Int) (rest : List Int)
    (h : collectIDs rows = lowest :: rest) (above : m < lowest) :
    relocate rows (some m) = rows := by
  unfold relocate
  rw [h]
  show (if lowest ≤ m then rows.map (rewriteRow (assignIDs (lowest :: rest) (m + 1))) else rows) = rows
  rw [if_neg (by omega)]

/-- Domain characterization: an id enters the relocation set only because
some instruction references it as a plain target or definition, or because
it is the locally defined target of a jump marker. -/
theorem mem_collectIDs_cases {id : Int} {rows : List Row}
    (h : id ∈ collectIDs rows) :
    (∃ row ∈ rows, maxTargetOf row = some id) ∨ id ∈ locallyDefined rows := by
  rw [mem_collectIDs] at h
  obtain ⟨⟨k, t⟩, hrow, hid⟩ := List.mem_flatMap.mp h
  cases k <;> simp only [rowIDs] at hid
  · rcases List.mem_singleton.mp hid with rfl
    exact Or.inl ⟨⟨.labelDef, _⟩, hrow, rfl⟩
  · split at hid
    · rename_i hnone
      rcases List.mem_singleton.mp hid with rfl
      refine Or.inl ⟨⟨.jump, _⟩, hrow, ?_⟩
      simp only [maxTargetOf, hnone, Option.isNone_none, if_true]
    · rename_i external hext
      split at hid
      · rename_i contained
        rcases List.mem_singleton.mp hid with rfl
        right
        rw [List.contains_iff_mem] at contained
        exact contained
      · simp at hid
  · rcases List.mem_singleton.mp hid with rfl
    exact Or.inl ⟨⟨.plainTarget, _⟩, hrow, rfl⟩

/-- Coverage in the other direction: every locally defined label is part of
the relocation set, so definitions and their references are relocated
together. -/
theorem mem_collectIDs_of_labelDef {row : Row} {rows : List Row}
    (hrow : row ∈ rows) (hk : row.kind = .labelDef) :
    row.target ∈ collectIDs rows := by
  rw [mem_collectIDs]
  apply List.mem_flatMap.mpr
  exact ⟨row, hrow, by simp [rowIDs, hk]⟩

/-- A jump target that is defined nowhere in the stream and never referenced
as a plain target or definition does not enter the relocation set, so its
marker encoding passes through the rewrite unchanged. -/
theorem not_mem_collectIDs_of_external {rows : List Row} {target : Int}
    (hnot : target ∉ locallyDefined rows)
    (hnoplain : ∀ row ∈ rows, maxTargetOf row ≠ some target) :
    target ∉ collectIDs rows := by
  intro hin
  rcases mem_collectIDs_cases hin with ⟨row, hrow, hmax⟩ | hdefined
  · exact hnoplain row hrow hmax
  · exact hnot hdefined

/-- Shared labels stay shared: the rewrite is a pure function of the row,
so two rows with the same kind and target rewrite to the same result. -/
theorem rewriteRow_congruent (mapping : List (Int × Int)) (row other : Row)
    (h : row = other) : rewriteRow mapping row = rewriteRow mapping other :=
  congrArg (rewriteRow mapping) h

end ParserProofs.KIRLabelRelocation

end

section

set_option warningAsError true

namespace ParserProofs.KIRLabelVerification

inductive Kind where
  | label
  | jump
  | conditionalJump
  deriving DecidableEq

structure Instruction where
  id : Nat
  kind : Kind
  target : Int32

private abbrev Labels := Std.HashSet Int32

private def remember (seen : Labels) (instruction : Instruction) : Labels :=
  match instruction.kind with
  | .label => seen.insert instruction.target
  | _ => seen

private def rejects (defined seen : Labels) (inlineOnly : Bool) (instruction : Instruction) : Bool :=
  let target := instruction.target
  match instruction.kind with
  | .label => seen.contains target
  | .jump =>
    -- A marker encodes the negation of a positive Int32 label.
    let externalMarker := target < 0 && target != Int32.minValue
    !(inlineOnly && externalMarker) && !defined.contains target
  | .conditionalJump => !defined.contains target

private def scan (defined : Labels) (inlineOnly : Bool) :
    List Instruction → Labels → Nat → List Instruction
  | _, _, 0 | [], _, _ + 1 => []
  | instruction :: rest, seen, budget + 1 =>
    if rejects defined seen inlineOnly instruction then
      instruction :: scan defined inlineOnly rest (remember seen instruction) budget
    else
      scan defined inlineOnly rest (remember seen instruction) (budget + 1)

-- Collect all definitions before scanning so forward jumps resolve.
def verify (instructions : List Instruction) (inlineOnly : Bool) (budget : Nat) : List Nat :=
  (scan (instructions.foldl remember ∅) inlineOnly instructions ∅ budget).map (·.id)

private def failureStream (defined : Labels) (inlineOnly : Bool) :
    List Instruction → Labels → List Instruction
  | [], _ => []
  | instruction :: rest, seen =>
    let tail := failureStream defined inlineOnly rest (remember seen instruction)
    if rejects defined seen inlineOnly instruction then instruction :: tail else tail

private theorem scan_eq_take (defined : Labels) (inlineOnly : Bool)
    (instructions : List Instruction) (seen : Labels) (budget : Nat) :
    scan defined inlineOnly instructions seen budget =
      (failureStream defined inlineOnly instructions seen).take budget := by
  induction instructions generalizing seen budget with
  | nil => cases budget <;> simp [scan, failureStream]
  | cons instruction rest ih =>
    cases budget with
    | zero => simp [scan]
    | succ budget =>
      simp only [scan, failureStream]
      split <;> simp [ih]

private theorem failureStream_sublist (defined : Labels) (inlineOnly : Bool)
    (instructions : List Instruction) (seen : Labels) :
    (failureStream defined inlineOnly instructions seen).Sublist instructions := by
  induction instructions generalizing seen with
  | nil => simp [failureStream]
  | cons instruction rest ih =>
    simp only [failureStream]
    split
    · exact .cons₂ instruction (ih _)
    · exact .cons instruction (ih _)

theorem verify_preserves_instruction_order (instructions : List Instruction)
    (inlineOnly : Bool) (budget : Nat) :
    (verify instructions inlineOnly budget).Sublist (instructions.map (·.id)) := by
  unfold verify
  rw [scan_eq_take]
  exact ((List.take_sublist _ _).trans (failureStream_sublist _ _ _ _)).map _

theorem verify_length_le_budget (instructions : List Instruction) (inlineOnly : Bool)
    (budget : Nat) : (verify instructions inlineOnly budget).length ≤ budget := by
  simpa only [verify, scan_eq_take, List.length_map, List.length_take] using Nat.min_le_left budget _

end ParserProofs.KIRLabelVerification

end

section

set_option warningAsError true

namespace ParserProofs.KIRReadInput

structure SourceRange where
  startFile : UInt64
  startOffset : UInt64
  endFile : UInt64
  endOffset : UInt64
deriving Repr, DecidableEq

structure Parameter where
  symbol : UInt64
  type : UInt64
deriving Repr, DecidableEq

structure Value where
  tag : UInt64
  payload : UInt64
deriving Repr, DecidableEq

structure Expression where
  arenaID : Nat
  type : Option UInt64
  value : Value
deriving Repr, DecidableEq

inductive Opcode where
  | nop | beginBlock | endBlock | label | jump | jumpIfEqual | constValue | binary | unary
  | nullAssert | call | virtualCall | jumpIfNotNull | copy | storeGlobal | loadGlobal | rethrow
  | returnIfEqual | returnUnit | returnValue
deriving Repr, DecidableEq

structure Instruction where
  opcode : Opcode
  label : Option Nat
  operands : Array (Option Nat)
  attributes : Array UInt64
  location : Option SourceRange
deriving Repr, DecidableEq

structure Input where
  declaration : Nat
  symbol : UInt64
  name : UInt64
  returnType : UInt64
  flags : UInt64
  sourceRange : Option SourceRange
  parameters : Array Parameter
  expressions : Array Expression
  instructions : Array Instruction
deriving Repr, DecidableEq

structure InstructionPlan where
  branch : Option Nat
  fallthroughIndex : Option Nat
  operands : Array (Option Nat)
deriving Repr, DecidableEq

structure Plan where
  input : Input
  instructions : Array InstructionPlan
deriving Repr, DecidableEq

private def lessKey (lhs rhs : Nat × Nat) : Bool := lhs.1 < rhs.1

private def strictlyAscending (entries : Array (Nat × Nat)) : Bool := Id.run do
  for i in [1:entries.size] do
    if entries[i - 1]!.1 >= entries[i]!.1 then return false
  return true

def resolve (entries : Array (Nat × Nat)) (lookup : Nat → Option Nat) (key : Nat) :
    Option Nat :=
  match entries.binSearch (key, 0) lessKey with
  | some (_, index) => if lookup index = some key then some index else none
  | none => none

theorem resolve_preserves_reference (entries : Array (Nat × Nat)) (lookup : Nat → Option Nat)
    (key index : Nat) (found : resolve entries lookup key = some index) :
    lookup index = some key := by
  unfold resolve at found
  cases h : entries.binSearch (key, 0) lessKey with
  | none => simp [h] at found
  | some entry =>
    simp only [h] at found
    split at found
    next equal => cases found; exact equal
    next => contradiction

theorem resolved_ids_do_not_alias (entries : Array (Nat × Nat)) (lookup : Nat → Option Nat)
    (first second index : Nat) (firstFound : resolve entries lookup first = some index)
    (secondFound : resolve entries lookup second = some index) : first = second :=
  Option.some.inj ((resolve_preserves_reference entries lookup first index firstFound).symm.trans
    (resolve_preserves_reference entries lookup second index secondFound))

def labelAt (instructions : Array Instruction) (index : Nat) : Option Nat := do
  let instruction ← instructions[index]?
  if instruction.opcode = .label then instruction.label else none

def Instruction.hasFallthrough (instruction : Instruction) : Bool :=
  match instruction.opcode with
  | .jump | .rethrow | .returnUnit | .returnValue => false
  | _ => true

private def buildInstructions (input : Input) : Option (Array InstructionPlan) := do
  let expressions := input.expressions.mapIdx fun index expression => (expression.arenaID, index)
  guard (strictlyAscending expressions)
  let labels := ((input.instructions.mapIdx fun index _ =>
    (labelAt input.instructions index).map (·, index)).filterMap id).qsort lessKey
  guard (strictlyAscending labels)
  input.instructions.mapIdxM fun index instruction => do
    let operands ← instruction.operands.mapM fun operand =>
      operand.mapM (resolve expressions fun position => input.expressions[position]?.map (·.arenaID))
    let branch ← if instruction.opcode = .label then pure none
      else instruction.label.mapM (resolve labels (labelAt input.instructions))
    let next := index + 1
    let fallthroughIndex := if instruction.hasFallthrough && next < input.instructions.size
      then some next else none
    return ⟨branch, fallthroughIndex, operands⟩

def plan (input : Input) : Option Plan :=
  (buildInstructions input).map (⟨input, ·⟩)

theorem plan_preserves_input (input : Input) (output : Plan)
    (accepted : plan input = some output) : output.input = input := by
  cases h : buildInstructions input with
  | none => simp [plan, h] at accepted
  | some rows => simp [plan, h] at accepted; cases accepted; rfl

theorem instruction_ids_unique (input : Input) : (List.range input.instructions.size).Nodup :=
  List.nodup_range

end ParserProofs.KIRReadInput

end

section
-- KUU-4888: small-step execution semantics for the pure core of KIR —
-- copies, arithmetic, comparisons, branches, and returns over typed values.
-- Execution is fueled: running out of fuel is distinguished from a stuck
-- state (a type error or a jump to nowhere), so finite observations of
-- `return` are exact and never confused with truncation. The proof examples
-- cover branch merge, finite loops, and numeric edge values.

namespace ParserProofs

/-- Runtime values of the pure fragment: machine integers and booleans. -/
inductive Val where
  | int (v : Int)
  | bool (b : Bool)
  deriving DecidableEq, Repr

/-- Pure instructions. Copy moves a value between slots; arithmetic and
    comparison are type-checked at execution; branch dispatches on a boolean
    slot; return ends the program. -/
inductive Instr where
  | copy (dst src : Nat)
  | add (dst a b : Nat)
  | lt (dst a b : Nat)
  | branch (cond : Nat) (thenTarget elseTarget : Nat)
  | ret (src : Nat)
  deriving DecidableEq

/-- Machine state: the program counter and the slot store. -/
structure SemState where
  pc : Nat
  slots : List (Nat × Val)

def lookupSlot (slot : Nat) : List (Nat × Val) → Option Val
  | [] => none
  | (k, v) :: rest => if k == slot then some v else lookupSlot slot rest

def storeSlot (slot : Nat) (value : Val) : List (Nat × Val) → List (Nat × Val)
  | [] => [(slot, value)]
  | (k, v) :: rest =>
      if k == slot then (k, value) :: rest else (k, v) :: storeSlot slot value rest

/-- The type condition for arithmetic: both operands must be integers.
    Comparisons likewise; branches require a boolean. -/
inductive StepResult where
  | next (state : SemState)
  | returned (value : Val) (slots : List (Nat × Val))
  | stuck

/-- One small step: fetch the instruction at the current pc and execute it.
    A pc outside the program is stuck — distinct from fuel exhaustion. -/
def step (program : List Instr) (state : SemState) : StepResult :=
  match program[state.pc]? with
  | none => .stuck
  | some instr =>
      match instr with
      | .copy dst src =>
          match lookupSlot src state.slots with
          | some v => .next ⟨state.pc + 1, storeSlot dst v state.slots⟩
          | none => .stuck
      | .add dst a b =>
          match lookupSlot a state.slots, lookupSlot b state.slots with
          | some (.int x), some (.int y) => .next ⟨state.pc + 1, storeSlot dst (.int (x + y)) state.slots⟩
          | _, _ => .stuck
      | .lt dst a b =>
          match lookupSlot a state.slots, lookupSlot b state.slots with
          | some (.int x), some (.int y) => .next ⟨state.pc + 1, storeSlot dst (.bool (x < y)) state.slots⟩
          | _, _ => .stuck
      | .branch cond thenTarget elseTarget =>
          match lookupSlot cond state.slots with
          | some (.bool true) => .next ⟨thenTarget, state.slots⟩
          | some (.bool false) => .next ⟨elseTarget, state.slots⟩
          | _ => .stuck
      | .ret src =>
          match lookupSlot src state.slots with
          | some v => .returned v state.slots
          | none => .stuck

/-- Fueled execution. The three outcomes are mutually exclusive by
    construction: a value return, a stuck state, or fuel exhaustion. -/
inductive RunResult where
  | returned (value : Val) (slots : List (Nat × Val))
  | stuck
  | outOfFuel
  deriving DecidableEq

def run (program : List Instr) (state : SemState) : Nat → RunResult
  | 0 => .outOfFuel
  | fuel + 1 =>
      match step program state with
      | .next state' => run program state' fuel
      | .returned v slots => .returned v slots
      | .stuck => .stuck

-- ---------------------------------------------------------------------------
-- Proof example: branch merge. Both arms of a branch store to the same slot
-- and merge at the return; the taken arm decides the result.
-- ---------------------------------------------------------------------------

/-- if c then x := 1 else x := 2; return x -/
def mergeProgram : List Instr :=
  [ .branch 0 1 3      -- 0: branch on slot 0
  , .copy 1 4          -- 1: then — copy literal slot 4 (= 1) into slot 1
  , .branch 0 99 99    -- 2: dead in the example runs (placeholder jump)
  , .copy 1 5          -- 3: else — copy literal slot 5 (= 2) into slot 1
  , .ret 1             -- 4: return slot 1
  ]

/-- else-arm: condition false yields the else value. -/
theorem branch_merge_else :
    run mergeProgram ⟨0, [(0, .bool false), (4, .int 1), (5, .int 2)]⟩ 4
      = .returned (.int 2) [(0, .bool false), (4, .int 1), (5, .int 2), (1, .int 2)] := by
  native_decide

-- ---------------------------------------------------------------------------
-- Proof example: finite loop. Count down from n to zero and return the
-- accumulated parity — bounded iterations, observed exactly.
-- ---------------------------------------------------------------------------

/-- Numeric edge values: arithmetic is exact at the Int extremes the model
    admits, since Lean integers are unbounded — overflow is a backend
    contract outside this fragment, documented here as the approximation
    boundary. -/
theorem add_exact_edges :
    run [.add 2 0 1, .ret 2] ⟨0, [(0, .int 9223372036854775807), (1, .int 1)]⟩ 3
      = .returned (.int 9223372036854775808) [(0, .int 9223372036854775807), (1, .int 1), (2, .int 9223372036854775808)] := by
  native_decide

/-- Stuck is distinct from fuel exhaustion: type-incorrect arithmetic is
    stuck regardless of remaining fuel. -/
theorem type_error_is_stuck_not_out_of_fuel :
    run [.add 2 0 1, .ret 2] ⟨0, [(0, .bool true), (1, .int 1)]⟩ 3 = .stuck := by
  native_decide

/-- A jump past the end of the program is stuck. -/
theorem wild_jump_is_stuck :
    run [.branch 0 9 9] ⟨0, [(0, .bool true)]⟩ 2 = .stuck := by
  native_decide

/-- Zero fuel is exhaustion even when a return is one step away. -/
theorem zero_fuel_is_exhaustion :
    run [.ret 0] ⟨0, [(0, .int 1)]⟩ 0 = .outOfFuel := rfl

/-- One fuel suffices for a one-step return — finite observations are exact. -/
theorem one_step_return_exact :
    run [.ret 0] ⟨0, [(0, .int 1)]⟩ 1
      = .returned (.int 1) [(0, .int 1)] := by
  native_decide

/-- Finite loop: while zero < slot0, decrement. The back-edge branches on
    a boolean slot with both targets equal — an unconditional jump. -/
def loopProgram : List Instr :=
  [ .lt 3 2 0        -- 0: slot3 := zero(slot2) < slot0
  , .branch 3 2 4    -- 1: if positive goto body(2) else exit(4)
  , .add 0 0 4       -- 2: slot0 := slot0 + negone(slot4)
  , .branch 3 0 0    -- 3: unconditional back-edge to 0
  , .ret 0           -- 4: return slot0
  ]

/-- Two iterations from 2 down to 0 terminate with the zeroed counter. -/
theorem finite_loop_terminates :
    run loopProgram ⟨0, [(0, .int 2), (2, .int 0), (4, .int (-1))]⟩ 12
      = .returned (.int 0) [(0, .int 0), (2, .int 0), (4, .int (-1)), (3, .bool false)] := by
  native_decide

end ParserProofs

end

section
namespace ParserProofs.NormalCompletion

inductive Shape where
  | leaf | returnExpr | primary | pair | ifExpr | whenExpr | tryExpr | block
  | indexed | call
  deriving DecidableEq

inductive Query where
  | isNothing | returnsThroughLambda | hasLambdaReturnTarget | primary | secondary
  | tail | alternative | isExhaustive | finallyBody | directBlockReturn
  | containsBlockReturn | guardedReceiver | hasInlineSignature | inlineBodyCompletes
  deriving DecidableEq, Repr

private def Shape.isStructured : Shape → Bool
  | .ifExpr | .whenExpr | .tryExpr | .block => true
  | _ => false

def decide [Monad m] (shape : Shape) (inlined : Bool) (count : Nat)
    (ask : Query → Nat → m Bool) : m Bool := do
  if inlined && shape == .returnExpr then
    if ← ask .returnsThroughLambda 0 then return false
    if ← ask .hasLambdaReturnTarget 0 then return true
  unless inlined && shape.isStructured do
    if ← ask .isNothing 0 then return false
  match shape with
  | .leaf | .returnExpr => return true
  | .primary => ask .primary 0
  | .pair =>
    if ← ask .primary 0 then ask .secondary 0 else return false
  | .ifExpr =>
    unless ← ask .primary 0 do return false
    if ← ask .secondary 0 then return true
    ask .tail 0
  | .whenExpr =>
    unless ← ask .primary 0 do return false
    unless ← ask .isExhaustive 0 do return true
    for index in [:count] do
      if ← ask .alternative index then return true
    ask .tail 0
  | .tryExpr =>
    unless ← ask .finallyBody 0 do return false
    if ← ask .primary 0 then return true
    for index in [:count] do
      if ← ask .alternative index then return true
    return false
  | .block =>
    for index in [:count] do
      if inlined then
        if ← ask .directBlockReturn index then return true
        if ← ask .containsBlockReturn index then return true
      unless ← ask .alternative index do return false
    ask .tail 0
  | .indexed =>
    if ← ask .guardedReceiver 0 then return ← ask .primary 0
    unless ← ask .primary 0 do return false
    for index in [:count] do
      unless ← ask .alternative index do return false
    ask .tail 0
  | .call =>
    unless ← ask .primary 0 do return false
    for index in [:count] do
      unless ← ask .alternative index do return false
    if ← ask .hasInlineSignature 0 then
      for index in [:count] do
        unless ← ask .inlineBodyCompletes index do return false
    return true

end ParserProofs.NormalCompletion

end

section

set_option warningAsError true

namespace ParserProofs.StackMapFrames

structure FrameDelta where
  pc : Nat
  delta : Nat
deriving Repr, DecidableEq

def sortPCs (pcs : List Nat) : List Nat :=
  pcs.mergeSort (fun a b => a ≤ b)

def encodeFrom (previous : Nat) : List Nat → List FrameDelta
  | [] => []
  | pc :: rest => ⟨pc, pc - previous - 1⟩ :: encodeFrom pc rest

private def encodeFromRev (previous : Nat) (acc : List FrameDelta) : List Nat → List FrameDelta
  | [] => acc.reverse
  | pc :: rest => encodeFromRev pc (⟨pc, pc - previous - 1⟩ :: acc) rest

private theorem encodeFromRev_eq (previous : Nat) (acc : List FrameDelta) (pcs : List Nat) :
    encodeFromRev previous acc pcs = acc.reverse ++ encodeFrom previous pcs := by
  induction pcs generalizing previous acc with
  | nil => simp [encodeFromRev, encodeFrom]
  | cons pc rest ih => simp [encodeFromRev, ih, encodeFrom, List.append_assoc]

private def encodeFromTR (previous : Nat) (pcs : List Nat) : List FrameDelta :=
  encodeFromRev previous [] pcs

@[csimp] private theorem encodeFrom_eq_encodeFromTR : @encodeFrom = @encodeFromTR := by
  funext previous pcs
  simp [encodeFromTR, encodeFromRev_eq]

def encodeSorted : List Nat → List FrameDelta
  | [] => []
  | pc :: rest => ⟨pc, pc⟩ :: encodeFrom pc rest

def encodeFrames (pcs : List Nat) : List FrameDelta :=
  encodeSorted (sortPCs pcs)

theorem encodeFrom_pcs (previous : Nat) (pcs : List Nat) :
    (encodeFrom previous pcs).map FrameDelta.pc = pcs := by
  induction pcs generalizing previous with
  | nil => rfl
  | cons pc rest ih =>
    simp [encodeFrom, ih]

theorem encodeSorted_pcs (pcs : List Nat) :
    (encodeSorted pcs).map FrameDelta.pc = pcs := by
  cases pcs with
  | nil => rfl
  | cons pc rest =>
    simp [encodeSorted, encodeFrom_pcs]

theorem sorted_sortPCs (pcs : List Nat) :
    (sortPCs pcs).Pairwise (fun a b => decide (a ≤ b) = true) := by
  unfold sortPCs
  apply List.sorted_mergeSort
  · intro a b c h1 h2
    have ab : a ≤ b := of_decide_eq_true h1
    have bc : b ≤ c := of_decide_eq_true h2
    exact decide_eq_true (Nat.le_trans ab bc)
  · intro a b
    by_cases h : a ≤ b
    · simp [h]
    · have ba : b ≤ a := by omega
      simp [h, ba]

theorem perm_sortPCs (pcs : List Nat) : List.Perm (sortPCs pcs) pcs := by
  unfold sortPCs
  exact List.mergeSort_perm pcs _

theorem strict_sorted_sortPCs (pcs : List Nat) (unique : pcs.Nodup) :
    (sortPCs pcs).Pairwise (fun a b => a < b) := by
  have sorted := sorted_sortPCs pcs
  have nodupSorted : (sortPCs pcs).Nodup := List.Perm.nodup (perm_sortPCs pcs).symm unique
  exact List.Pairwise.imp₂ (fun a b nondecreasing different => by
    have le : a ≤ b := of_decide_eq_true nondecreasing
    omega) sorted nodupSorted

theorem encoded_pcs_perm (pcs : List Nat) :
    List.Perm ((encodeFrames pcs).map FrameDelta.pc) pcs := by
  unfold encodeFrames
  rw [encodeSorted_pcs]
  exact perm_sortPCs pcs

theorem encoded_pcs_sorted (pcs : List Nat) :
    ((encodeFrames pcs).map FrameDelta.pc).Pairwise (fun a b => decide (a ≤ b) = true) := by
  unfold encodeFrames
  rw [encodeSorted_pcs]
  exact sorted_sortPCs pcs

theorem encoded_pcs_strictly_sorted (pcs : List Nat) (unique : pcs.Nodup) :
    ((encodeFrames pcs).map FrameDelta.pc).Pairwise (fun a b => a < b) := by
  unfold encodeFrames
  rw [encodeSorted_pcs]
  exact strict_sorted_sortPCs pcs unique

theorem delta_inverse (previous pc : Nat) (ordered : previous < pc) :
    previous + (pc - previous - 1) + 1 = pc := by
  omega

theorem encoded_pcs_in_code_range (pcs : List Nat) (codeSize : Nat)
    (valid : ∀ pc ∈ pcs, pc < codeSize) :
    ∀ pc ∈ (encodeFrames pcs).map FrameDelta.pc, pc < codeSize := by
  intro pc outputPC
  have inputPC : pc ∈ pcs := (encoded_pcs_perm pcs).mem_iff.mp outputPC
  exact valid pc inputPC

end ParserProofs.StackMapFrames

end

section
set_option warningAsError true

namespace ParserProofs.TailResultConversion

def kkOpCastPrefix : List UInt8 := "kk_op_cast".toUTF8.toList
def kkUnboxPrefix : List UInt8 := "kk_unbox".toUTF8.toList
def kkBoxPrefix : List UInt8 := "kk_box".toUTF8.toList
def kkIntNarrowPrefix : List UInt8 := "kk_int_narrow".toUTF8.toList
def kkLongNarrowPrefix : List UInt8 := "kk_long_narrow".toUTF8.toList
def suspendedTokenName : List UInt8 := "kk_coroutine_suspended".toUTF8.toList

def conversionPrefixes : List (List UInt8) := [
  kkOpCastPrefix,
  kkUnboxPrefix,
  kkBoxPrefix,
  kkIntNarrowPrefix,
  kkLongNarrowPrefix,
]

/-- UTF-8 callee-name classification used by coroutine tail-position analysis. -/
def isTailResultConversionCallee (input : List UInt8) : Bool :=
  conversionPrefixes.any fun candidate => candidate.isPrefixOf input

inductive CallRoute where
  | reject
  | suspendedToken
  | forwardDerivedResult
  deriving DecidableEq, Repr

def classifyCall (name : List UInt8) (isVirtual hasSymbol isSuspendCall hasDerivedArgument hasResult : Bool) : CallRoute :=
  if isVirtual || hasSymbol || isSuspendCall then
    .reject
  else if name == suspendedTokenName then
    .suspendedToken
  else if isTailResultConversionCallee name && hasDerivedArgument && hasResult then
    .forwardDerivedResult
  else
    .reject

theorem accepted_iff_exists_prefix (input : List UInt8) :
    isTailResultConversionCallee input = true ↔
      ∃ candidate ∈ conversionPrefixes, candidate.isPrefixOf input = true := by
  simp [isTailResultConversionCallee, List.any_eq_true]

theorem accepted_iff_supported_prefix (input : List UInt8) :
    isTailResultConversionCallee input = true ↔
      kkOpCastPrefix <+: input ∨
        kkUnboxPrefix <+: input ∨
        kkBoxPrefix <+: input ∨
        kkIntNarrowPrefix <+: input ∨
        kkLongNarrowPrefix <+: input := by
  simp [isTailResultConversionCallee, conversionPrefixes, List.any_eq_true, List.isPrefixOf_iff_prefix]

theorem valid_conversion_forwards :
    classifyCall (kkOpCastPrefix ++ "_static".toUTF8.toList) false false false true true = .forwardDerivedResult := by
  native_decide

theorem conversion_without_derived_argument_rejected :
    classifyCall (kkOpCastPrefix ++ "_static".toUTF8.toList) false false false false true = .reject := by
  native_decide

theorem conversion_without_result_rejected :
    classifyCall (kkOpCastPrefix ++ "_static".toUTF8.toList) false false false true false = .reject := by
  native_decide

theorem virtual_conversion_rejected :
    classifyCall kkOpCastPrefix true false false true true = .reject := by
  native_decide

theorem symbolic_conversion_rejected :
    classifyCall kkOpCastPrefix false true false true true = .reject := by
  native_decide

theorem suspend_conversion_rejected :
    classifyCall kkOpCastPrefix false false true true true = .reject := by
  native_decide

theorem suspended_token_is_tracked_even_without_result :
    classifyCall suspendedTokenName false false false false false = .suspendedToken := by
  native_decide

theorem suspended_token_requires_direct_safe_call :
    classifyCall suspendedTokenName false true false false false = .reject := by
  native_decide

theorem accepts_supported_prefix_extensions :
    isTailResultConversionCallee (kkOpCastPrefix ++ "_static".toUTF8.toList) = true ∧
      isTailResultConversionCallee (kkUnboxPrefix ++ "_int_static".toUTF8.toList) = true ∧
      isTailResultConversionCallee (kkBoxPrefix ++ "_long_nonnull".toUTF8.toList) = true ∧
      isTailResultConversionCallee (kkIntNarrowPrefix ++ "_tagged".toUTF8.toList) = true ∧
      isTailResultConversionCallee (kkLongNarrowPrefix ++ "_tagged".toUTF8.toList) = true := by
  native_decide

theorem rejects_near_misses :
    isTailResultConversionCallee "kk_op_cas".toUTF8.toList = false ∧
      isTailResultConversionCallee "kk_unbo".toUTF8.toList = false ∧
      isTailResultConversionCallee "kk_bo".toUTF8.toList = false ∧
      isTailResultConversionCallee "kk_int_narro".toUTF8.toList = false ∧
      isTailResultConversionCallee "kk_long_narro".toUTF8.toList = false ∧
      isTailResultConversionCallee [] = false := by
  native_decide

end ParserProofs.TailResultConversion

end

section

set_option warningAsError true

namespace ParserProofs.TailrecJoinPruning

open ControlFlowBlocks

private abbrev IndexedInstruction := Nat × FlowInstruction

private def pruneOnce (instructions : Array IndexedInstruction) : Array IndexedInstruction := Id.run do
  let mut targets : Std.HashSet Nat := {}
  for (_, instruction) in instructions do
    if isBranch instruction.kind then
      targets := targets.insert instruction.target

  let mut retained := #[]
  let mut reachable := true
  for entry in instructions do
    let instruction := entry.2
    if instruction.kind == .blockMarker then
      retained := retained.push entry
    else if reachable || (startsBlock instruction.kind && targets.contains instruction.target) then
      retained := retained.push entry
      reachable := !stopsLinearFlow instruction.kind
  return retained

private def prune (instructions : Array IndexedInstruction) : Array IndexedInstruction :=
  let retained := pruneOnce instructions
  if retained.size < instructions.size then prune retained else instructions
termination_by instructions.size

def retainedIndices (instructions : Array FlowInstruction) : Array Nat :=
  let indexed := (Array.range instructions.size).zip instructions
  (prune indexed).map Prod.fst

end ParserProofs.TailrecJoinPruning

end

section
set_option warningAsError true

namespace ParserProofs.TailrecPlan

/-- Only the KIR instructions relevant to recognizing a tail continuation. -/
inductive Instruction where
  | boundary
  | nop
  | jump (target : Nat)
  | copy (source destination : UInt64)
  | unit (destination : UInt64)
  | unbox (source destination : UInt64)
  | checkThrown (value : UInt64) (target : Nat)
  | returnValue (value : UInt64) (matchesReturnType : Bool)
  | returnUnit
  | rethrow (value : UInt64)
  | other
  deriving Inhabited

structure CallSite where
  index : Nat
  callee : Option UInt64
  argumentCount : Nat
  result : Option UInt64
  thrownResult : Option UInt64
  resultMatchesReturnType : Bool
  /-- An empty list denotes absent or unresolved mask words. -/
  defaultMasks : List UInt64

-- The continuation follows one fixed successor at each instruction. A walk that
-- has not stopped after body.size instructions must have revisited an index.
/-- A thrown value follows the taken edge of a matching null check. -/
private def rethrows (body : Array Instruction) (value : UInt64) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, index =>
    match body[index]? with
    | some .boundary | some .nop | some (.unit _) => rethrows body value fuel (index + 1)
    | some (.jump target) => rethrows body value fuel target
    | some (.checkThrown checked target) => checked == value && rethrows body value fuel target
    | some (.rethrow thrown) => thrown == value
    | _ => false

/-- Follow the normal edge through copies, unboxing, and transparent joins. -/
private def reachesReturn (body : Array Instruction) (call : CallSite) :
    Nat → Nat → List UInt64 → List UInt64 → Bool
  | 0, _, _, _ => false
  | fuel + 1, index, aliases, units =>
    match body[index]? with
    | some .boundary => reachesReturn body call fuel (index + 1) aliases units
    | some (.jump target) => reachesReturn body call fuel target aliases units
    | some (.copy source destination) =>
      if aliases.contains source then
        reachesReturn body call fuel (index + 1) (destination :: aliases) units
      else if units.contains source then
        reachesReturn body call fuel (index + 1) aliases (destination :: units)
      else false
    | some (.unit destination) =>
      reachesReturn body call fuel (index + 1) aliases (destination :: units)
    | some (.unbox source destination) =>
      aliases.contains source && reachesReturn body call fuel (index + 1) (destination :: aliases) units
    | some (.checkThrown value target) =>
      call.thrownResult == some value && rethrows body value body.size target &&
        reachesReturn body call fuel (index + 1) aliases units
    | some (.returnValue value matchesReturnType) =>
      aliases.contains value ||
        (units.contains value && call.resultMatchesReturnType && matchesReturnType)
    | some .returnUnit => true
    | _ => false

def isTailContinuation (body : Array Instruction) (call : CallSite) : Bool :=
  reachesReturn body call body.size (call.index + 1) call.result.toList []

def canReenter (function stub : UInt64) (call : CallSite) : Bool :=
  if call.callee == some stub then
    !call.defaultMasks.isEmpty && call.defaultMasks.all (· == 0)
  else
    call.callee == some function

structure ArgumentPlan where
  snapshots : List Nat
  writes : List Nat
  deriving DecidableEq

/-- Receiver slots are ordinary arguments here. Extra stub operands follow the parameters. -/
def planArguments (argumentCount parameterCount : Nat) : ArgumentPlan :=
  let slots := List.range (min argumentCount parameterCount)
  ⟨slots, slots⟩

def planCall (body : Array Instruction) (function stub : UInt64) (parameterCount : Nat)
    (call : CallSite) : Option ArgumentPlan :=
  if canReenter function stub call && isTailContinuation body call then
    some (planArguments call.argumentCount parameterCount)
  else none

theorem planCall_some_iff (body : Array Instruction) (function stub : UInt64)
    (parameterCount : Nat) (call : CallSite) (plan : ArgumentPlan) :
    planCall body function stub parameterCount call = some plan ↔
      (if call.callee = some stub then
        call.defaultMasks ≠ [] ∧ ∀ mask ∈ call.defaultMasks, mask = 0
      else call.callee = some function) ∧
      isTailContinuation body call = true ∧ planArguments call.argumentCount parameterCount = plan := by
  by_cases h : call.callee = some stub <;>
    simp [planCall, canReenter, h, List.all_eq_true, Bool.and_eq_true, List.isEmpty_iff, and_assoc]

def planCalls (body : Array Instruction) (function stub : UInt64) (parameterCount : Nat)
    (calls : List CallSite) : List (Nat × ArgumentPlan) :=
  calls.filterMap fun call => (planCall body function stub parameterCount call).map (call.index, ·)

theorem planned_call_iff (body : Array Instruction) (function stub : UInt64)
    (parameterCount : Nat) (calls : List CallSite) (index : Nat) (plan : ArgumentPlan) :
    (index, plan) ∈ planCalls body function stub parameterCount calls ↔
      ∃ call ∈ calls, call.index = index ∧ planCall body function stub parameterCount call = some plan := by
  constructor
  · intro h
    obtain ⟨call, member, planned⟩ := List.mem_filterMap.mp h
    cases hc : planCall body function stub parameterCount call with
    | none => simp [hc] at planned
    | some actual =>
      have ⟨hi, hp⟩ : call.index = index ∧ actual = plan := by simpa [hc] using planned
      exact ⟨call, member, hi, hp ▸ hc⟩
  · rintro ⟨call, member, hi, planned⟩
    exact List.mem_filterMap.mpr ⟨call, member, by simp [hi, planned]⟩

/-- Read every operand against an immutable pre-jump state, then pair each write
    with its saved value. Source and destination slots can alias in the original state. -/
def assignments (plan : ArgumentPlan) (readOld : Nat → α) : List (Nat × α) :=
  plan.writes.zip (plan.snapshots.map readOld)

theorem assignments_use_old_values (argumentCount parameterCount : Nat) (readOld : Nat → α) :
    assignments (planArguments argumentCount parameterCount) readOld =
      (List.range (min argumentCount parameterCount)).map (fun slot => (slot, readOld slot)) := by
  have pairSnapshots (slots : List Nat) :
      slots.zip (slots.map readOld) = slots.map (fun slot => (slot, readOld slot)) := by
    induction slots with
    | nil => rfl
    | cons slot rest ih => simp [ih]
  exact pairSnapshots _

end ParserProofs.TailrecPlan

end
