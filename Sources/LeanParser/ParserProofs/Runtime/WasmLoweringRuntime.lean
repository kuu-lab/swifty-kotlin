import BackendProofs.WasmLowering

set_option warningAsError true

namespace ParserProofs.Runtime.WasmBoxUnboxFFI

open ParserProofs.WasmBoxUnbox

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def familyTag : WBUNameFamily → UInt64
  | .none => 0
  | .box => 1
  | .unbox => 2

/-- Input: UTF-8 byte count and bytes. Output: family tag, helper byte count and bytes. -/
private def plan (read : Nat → UInt64) (total : Nat) : Except String (Array UInt64) := do
  if total == 0 then throw "Wasm box/unbox classification expects a name byte count"
  let byteCount := (read 0).toNat
  if byteCount + 1 != total then
    throw "Wasm box/unbox classification input has trailing or missing words"
  let mut reversed : WBUBytes := []
  for offset in [:byteCount] do
    let word := read (offset + 1)
    if word > 255 then
      throw "Wasm box/unbox classification input is not a byte sequence"
    reversed := word.toUInt8 :: reversed
  let name := reversed.reverse
  let family := wbuFamily name
  let helper := (wbuHelperFor family name).getD []
  return ([familyTag family, UInt64.ofNat helper.length] ++ helper.map UInt8.toUInt64).toArray

-- Compatibility ABI shares the same plan as the generated typed route.
@[export kswiftk_lean_wasm_box_unbox_classify]
def classify (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let words ← match plan (fun i => readInput context i.toUInt64) inputCount.toNat with
    | .error message => throw (IO.userError message)
    | .ok words => pure words
  for i in [:words.size] do
    writeOutput context i.toUInt64 (words[i]?.getD 0)
  return words.size.toUInt64

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  words : Array UInt64

-- @describe word ParserProofs.Runtime.WasmBoxUnboxFFI.run
def run (input : Input) : Result :=
  match plan (fun i => input.words[i]?.getD 0xFFFFFFFFFFFFFFFF) input.words.size with
  | .error _ => ⟨false, #[]⟩
  | .ok words => ⟨true, words⟩

end ParserProofs.Runtime.WasmBoxUnboxFFI

namespace ParserProofs.Runtime.WasmBranchDepth

@[extern "kswiftk_lean_read_wasm_branch_label"]
opaque readActiveLabel (context index : USize) : UInt32

def search (reader : Nat → UInt32) (target : UInt32) : Nat → Nat → Option Nat
  | 0, _ => none
  | Nat.succ count, depth =>
    if reader count = target then some depth
    else search reader target count (depth + 1)

def branchDepth (reader : Nat → UInt32) (count : Nat) (target : UInt32) : Option Nat :=
  search reader target count 0

theorem searchNoneOfNoMatches
    (reader : Nat → UInt32) (target : UInt32) (count depth : Nat)
    (absent : ∀ index, index < count → reader index ≠ target) :
    search reader target count depth = none := by
  induction count generalizing depth with
  | zero => rfl
  | succ count ih =>
    change (if reader count = target then some depth else search reader target count (depth + 1)) = none
    rw [ite_eq_right (absent count (by omega))]
    apply ih (depth + 1)
    intro index beforeEnd
    exact absent index (by omega)

theorem searchFoundIsNearest
    (reader : Nat → UInt32) (target : UInt32) :
    ∀ count depth result,
      search reader target count depth = some result →
      ∃ index, index < count ∧ index + result + 1 = count + depth ∧ reader index = target ∧
        ∀ inner, index < inner → inner < count → reader inner ≠ target := by
  intro count
  induction count with
  | zero =>
    intro depth result found
    simp [search] at found
  | succ count ih =>
    intro depth result found
    change (if reader count = target then some depth else search reader target count (depth + 1)) = some result at found
    by_cases atEnd : reader count = target
    · simp [atEnd] at found
      subst result
      refine ⟨count, by omega, by omega, atEnd, ?_⟩
      intro inner afterMatch beforeEnd
      omega
    · rw [ite_eq_right atEnd] at found
      obtain ⟨index, beforeEnd, position, matched, nearest⟩ := ih (depth + 1) result found
      refine ⟨index, by omega, by omega, matched, ?_⟩
      intro inner afterMatch beforeEnd
      by_cases isLast : inner = count
      · subst inner
        exact atEnd
      · exact nearest inner afterMatch (by omega)

theorem branchDepthMissing
    (reader : Nat → UInt32) (count : Nat) (target : UInt32)
    (absent : ∀ index, index < count → reader index ≠ target) :
    branchDepth reader count target = none := by
  exact searchNoneOfNoMatches reader target count 0 absent

theorem branchDepthUsesInnermostMatch
    (reader : Nat → UInt32) (count : Nat) (target : UInt32) (depth : Nat)
    (found : branchDepth reader count target = some depth) :
    ∃ index, index < count ∧ index + depth + 1 = count ∧ reader index = target ∧
      ∀ inner, index < inner → inner < count → reader inner ≠ target := by
  exact searchFoundIsNearest reader target count 0 depth found

@[export kswiftk_lean_wasm_branch_depth]
def branchDepthFrom (context count : USize) (target : UInt32) : UInt64 :=
  match branchDepth (fun index => readActiveLabel context index.toUSize) count.toNat target with
  | none => 0
  | some depth => depth.toUInt64 + 1

end ParserProofs.Runtime.WasmBranchDepth

/-
Record-shaped wasm control flow interval scan for the generated word binding.
Input: label count, (label, position) rows, then (target, source) rows.
Output: acceptance flag word first, then (label, open, close, isLoop) rows —
identical to the original ABI's flat layout. Invalid inputs yield valid = 0.
-/

namespace ParserProofs.Runtime.WasmControlFlowIntervalsScan

open ParserProofs.WasmControlFlowIntervals

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

-- @describe word ParserProofs.Runtime.WasmControlFlowIntervalsScan.run
def run (input : Input) : Result :=
  let values := input.values
  if values.size == 0 then ⟨0, #[]⟩ else
  let labelCount := (inputAt values 0).toNat
  let edgeStart := 1 + 2 * labelCount
  if edgeStart > values.size || (values.size - edgeStart) % 2 != 0 then ⟨0, #[]⟩ else
  let labels := ((List.range labelCount).map fun index =>
    let offset := 1 + 2 * index
    (⟨(inputAt values offset).toUInt32, (inputAt values (offset + 1)).toNat⟩ : LabelPosition))
  let edges := ((List.range ((values.size - edgeStart) / 2)).map fun index =>
    let offset := edgeStart + 2 * index
    (⟨(inputAt values offset).toUInt32, (inputAt values (offset + 1)).toNat⟩ : BranchEdge))
  match plan labels edges with
  | none => ⟨1, #[0]⟩
  | some intervals =>
    let rows := intervals.flatMap fun interval =>
      [interval.label.toUInt64, UInt64.ofNat interval.openAt, UInt64.ofNat interval.closeAt, if interval.isLoop then 1 else 0]
    ⟨1, ([1] ++ rows).toArray⟩

end ParserProofs.Runtime.WasmControlFlowIntervalsScan

namespace ParserProofs.Runtime.WasmDispatcherBlocksScan

open ParserProofs.ControlFlowBlocks

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

/-
Input rows are (kind, label), where kind is 0 for plain instructions, 1 for labels,
and 2 for instructions that end a block. Output starts with the block count,
followed by half-open (start, end) rows and then (label, block index) rows.
-/
-- @describe word ParserProofs.Runtime.WasmDispatcherBlocksScan.run
def run (input : Input) : Result := Id.run do
  if input.words.size % 2 != 0 then return ⟨#[]⟩
  let mut instructions : Array FlowInstruction := #[]
  for index in [:input.words.size / 2] do
    let kind := match input.words[index * 2]! with
      | 1 => FlowKind.label
      | 2 => FlowKind.terminal
      | _ => FlowKind.other
    instructions := instructions.push ⟨kind, input.words[index * 2 + 1]!.toNat⟩
  let plan := ParserProofs.WasmDispatcherBlocks.plan instructions
  let mut output := #[UInt64.ofNat plan.blocks.size]
  for (start, stop) in plan.blocks do
    output := (output.push (UInt64.ofNat start)).push (UInt64.ofNat stop)
  for (label, block) in plan.labels do
    output := (output.push (UInt64.ofNat label)).push (UInt64.ofNat block)
  return ⟨output⟩

end ParserProofs.Runtime.WasmDispatcherBlocksScan

namespace ParserProofs.Runtime.WasmFunctionNameFFI

open ParserProofs.WasmFunctionName

@[extern "kswiftk_lean_wasm_function_name_query"]
opaque query (context : USize) (kind : UInt8) (endOffset : UInt64) : UInt64

private def Query.tag : ParserProofs.WasmFunctionName.Query → UInt8
  | .namespaceSeparator => 0
  | .syntheticIDSuffix => 1
  | .numberSuffix => 2
  | .syntheticPrefix => 3

-- @describe borrowedQueryScan ParserProofs.Runtime.WasmFunctionNameFFI.compute ParserProofs.Runtime.WasmFunctionNameFFI.query
@[export kswiftk_lean_wasm_function_name_end]
def compute (context : USize) (endOffset : UInt64) : UInt64 :=
  demangledEnd (fun kind endOffset =>
    let result := query context (Query.tag kind) endOffset
    if result == 18446744073709551615 then none else some result) endOffset

end ParserProofs.Runtime.WasmFunctionNameFFI

/-
Record-shaped wasm local slot planning for the generated scan binding. The
input layout is identical to the original word stream; the output trailing
array reproduces the original `[assignmentCount, pairs..., scratch, next]`
encoding exactly. Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.WasmLocalSlots

open ParserProofs.WasmLocalSlots

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def readNatV (vals : Array UInt64) (total index : Nat) : Option Nat :=
  if index >= total then none else some (vals.getD index 0).toNat

private def readPairsV (vals : Array UInt64) (total index count : Nat) : Option (List (Nat × Nat) × Nat) :=
  if index > total || count * 2 > total - index then none
  else
    let pairs := (List.range count).map fun offset =>
      ((vals.getD (index + offset * 2) 0).toNat, (vals.getD (index + offset * 2 + 1) 0).toNat)
    some (pairs, index + count * 2)

private def readNatsV (vals : Array UInt64) (total index count : Nat) : Option (List Nat × Nat) :=
  if index > total || count > total - index then none
  else
    let ns := (List.range count).map fun offset => (vals.getD (index + offset) 0).toNat
    some (ns, index + count)

-- @describe word ParserProofs.Runtime.WasmLocalSlots.run
def run (input : Input) : Result :=
  let vals := input.words
  let total := vals.size
  match readNatV vals total 0, readNatV vals total 1, readNatV vals total 2, readNatV vals total 3 with
  | some paramCount, some bodyCount, some reuseWord, some defCount =>
    if reuseWord > 1 then ⟨0, #[]⟩ else
    match readPairsV vals total 4 defCount with
    | none => ⟨0, #[]⟩
    | some (defs, useCountIndex) =>
      match readNatV vals total useCountIndex with
      | none => ⟨0, #[]⟩
      | some useCount =>
        match readPairsV vals total (useCountIndex + 1) useCount with
        | none => ⟨0, #[]⟩
        | some (uses, boundaryCountIndex) =>
          match readNatV vals total boundaryCountIndex with
          | none => ⟨0, #[]⟩
          | some boundaryCount =>
            match readNatsV vals total (boundaryCountIndex + 1) boundaryCount with
            | none => ⟨0, #[]⟩
            | some (boundaries, loopCountIndex) =>
              match readNatV vals total loopCountIndex with
              | none => ⟨0, #[]⟩
              | some loopCount =>
                match readPairsV vals total (loopCountIndex + 1) loopCount with
                | none => ⟨0, #[]⟩
                | some (loops, finalIndex) =>
                  if finalIndex != total then ⟨0, #[]⟩ else
                  let result := wlPlan {
                    paramCount := paramCount
                    bodyCount := bodyCount
                    reuse := reuseWord == 1
                    defs := defs
                    uses := uses
                    boundaries := boundaries
                    loops := loops
                  }
                  let assignmentWords := result.assignments.flatMap fun pair =>
                    [UInt64.ofNat pair.1, UInt64.ofNat pair.2]
                  ⟨1, (([UInt64.ofNat result.assignments.length] ++ assignmentWords ++
                    [UInt64.ofNat result.scratchLocal, UInt64.ofNat result.nextLocal])).toArray⟩
  | _, _, _, _ => ⟨0, #[]⟩

end ParserProofs.Runtime.WasmLocalSlots

namespace ParserProofs.Runtime.WasmMemberThunkFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/-- Input: optional parameter count, then length-prefixed UTF-8 name components.
    Output is empty for no match, or the arity followed by the helper's UTF-8 bytes. -/
private def plan (read : Nat → UInt64) (total : Nat) : Except String (Array UInt64) := do
  if total == 0 then
    throw "Wasm member thunk input is missing the parameter count"
  let parameterCount := match (read 0).toNat with
    | 0 => none
    | count + 1 => some count
  let mut components := #[]
  let mut index := 1
  for _ in [:total - 1] do
    if index == total then break
    let count := (read index).toNat
    index := index + 1
    if count > total - index then
      throw "Wasm member thunk input ended inside a name component"
    let mut bytes := ByteArray.empty
    for offset in [:count] do
      let word := read (index + offset)
      if word > 255 then
        throw "Wasm member thunk name contains a non-byte word"
      bytes := bytes.push word.toUInt8
    let some component := String.fromUTF8? bytes
      | throw "Wasm member thunk name is not UTF-8"
    components := components.push component
    index := index + count
  let some thunk := WasmMemberThunk.select components.toList parameterCount | return #[]
  return #[UInt64.ofNat thunk.arity] ++ thunk.helper.toUTF8.data.map UInt8.toUInt64

-- Compatibility ABI shares the same plan as the generated typed route.
@[export kswiftk_lean_wasm_member_thunk_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let words ← match plan (fun i => readInput context i.toUInt64) inputCount.toNat with
    | .error message => throw (IO.userError message)
    | .ok words => pure words
  for i in [:words.size] do
    writeOutput context i.toUInt64 (words[i]?.getD 0)
  return words.size.toUInt64

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  words : Array UInt64

-- @describe word ParserProofs.Runtime.WasmMemberThunkFFI.run
def run (input : Input) : Result :=
  match plan (fun i => input.words[i]?.getD 0xFFFFFFFFFFFFFFFF) input.words.size with
  | .error _ => ⟨false, #[]⟩
  | .ok words => ⟨true, words⟩

end ParserProofs.Runtime.WasmMemberThunkFFI

/-
Record-shaped wasm element-table slot registration for the generated scan
binding. Input layout `[tableCount, table..., function]`; slot and the new
table count are fixed outputs with the complete new table in the trailing
array. Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.WasmTableSlots

open ParserProofs.WasmTableSlots

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  slot : UInt64
  tableCount : UInt64
  table : Array UInt64

-- @describe word ParserProofs.Runtime.WasmTableSlots.run
def run (input : Input) : Result :=
  let total := input.words.size
  if total < 1 then
    ⟨0, 0, 0, #[]⟩
  else
    let tableCount := (input.words.getD 0 0).toNat
    if tableCount + 2 != total then
      ⟨0, 0, 0, #[]⟩
    else
      let table := (List.range tableCount).map fun offset =>
        (input.words.getD (offset + 1) 0).toNat
      let function := (input.words.getD (tableCount + 1) 0).toNat
      let (slot, newTable) := wtRegister table function
      ⟨1, UInt64.ofNat slot, UInt64.ofNat newTable.length, (newTable.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.WasmTableSlots
