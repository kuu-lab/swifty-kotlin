set_option warningAsError true

namespace ParserProofs.ControlFlowBlocks

inductive FlowKind where
  | other
  | label
  | jump
  | conditionalJump
  | terminal
  | blockMarker
deriving Repr, DecidableEq

structure FlowInstruction where
  kind : FlowKind
  target : Nat
deriving Repr, DecidableEq

def putLabel (entries : List (Nat × Nat)) (label index : Nat) : List (Nat × Nat) :=
  if entries.any (fun entry => entry.1 = label) then
    entries.map (fun entry => if entry.1 = label then (label, index) else entry)
  else
    entries ++ [(label, index)]

def labelEntries (instructions : List FlowInstruction) : List (Nat × Nat) :=
  instructions.zipIdx.foldl (fun entries pair =>
    if pair.1.kind = .label then putLabel entries pair.1.target pair.2 else entries) []

def lookupLabel (entries : List (Nat × Nat)) (label : Nat) : Option Nat :=
  (entries.find? (fun entry => entry.1 = label)).map Prod.snd

def isBranch (kind : FlowKind) : Bool :=
  kind = .jump || kind = .conditionalJump

def startsBlock (kind : FlowKind) : Bool :=
  kind = .label

def stopsLinearFlow (kind : FlowKind) : Bool :=
  kind = .jump || kind = .terminal

def endsFallthrough (kind : FlowKind) : Bool :=
  stopsLinearFlow kind || kind = .conditionalJump

def isLeader (previous current : FlowKind) : Bool :=
  startsBlock current || endsFallthrough previous

def markInstruction (entries : List (Nat × Nat)) (marks : List Bool)
    (instruction : FlowInstruction) (index : Nat) : List Bool :=
  let markedLabel :=
    if startsBlock instruction.kind then marks.set index true else marks
  let markedTarget :=
    if isBranch instruction.kind then
      match lookupLabel entries instruction.target with
      | some targetIndex => markedLabel.set targetIndex true
      | none => markedLabel
    else
      markedLabel
  if endsFallthrough instruction.kind then markedTarget.set (index + 1) true else markedTarget

def leaderMarks (instructions : List FlowInstruction) : List Bool :=
  let entries := labelEntries instructions
  let initial := (List.replicate instructions.length false).set 0 true
  instructions.zipIdx.foldl (fun marks pair => markInstruction entries marks pair.1 pair.2) initial

def assignBlocksAux (instructions : List FlowInstruction) (marks : List Bool)
    (index current : Nat) : List Nat :=
  match instructions with
  | [] => []
  | _ :: rest =>
    let assigned :=
      if index = 0 then 0
      else if marks.getD index false then current + 1
      else current
    assigned :: assignBlocksAux rest marks (index + 1) assigned

def blockAssignments (instructions : List FlowInstruction) : List Nat :=
  assignBlocksAux instructions (leaderMarks instructions) 0 0

def blockCount (assignments : List Nat) : Nat :=
  match assignments.getLast? with
  | some last => last + 1
  | none => 0

def insertUnique (value : Nat) (values : List Nat) : List Nat :=
  if values.contains value then values else values ++ [value]

def dedupePreserve (values : List Nat) : List Nat :=
  values.foldl (fun unique value => insertUnique value unique) []

def successorsFor (entries : List (Nat × Nat)) (assignments : List Nat)
    (instruction : FlowInstruction) (block totalBlocks : Nat) : List Nat :=
  let targeted :=
    match instruction.kind with
    | .jump | .conditionalJump =>
      match lookupLabel entries instruction.target with
      | some targetIndex =>
        if targetIndex < assignments.length then [assignments.getD targetIndex 0] else []
      | none => []
    | _ => []
  let withFallthrough :=
    match instruction.kind with
    | .jump => targeted
    | .conditionalJump =>
      if block + 1 < totalBlocks then targeted ++ [block + 1] else targeted
    | .terminal => []
    | _ =>
      if block + 1 < totalBlocks then [block + 1] else []
  dedupePreserve withFallthrough

def isBlockEnd (assignments : List Nat) (index block : Nat) : Bool :=
  index + 1 = assignments.length || assignments.getD (index + 1) 0 != block

def controlFlowEdges (instructions : List FlowInstruction) : List (Nat × Nat) :=
  let entries := labelEntries instructions
  let assignments := blockAssignments instructions
  let totalBlocks := blockCount assignments
  instructions.zipIdx.foldl (fun edges pair =>
    let block := assignments.getD pair.2 0
    if isBlockEnd assignments pair.2 block then
      edges ++ (successorsFor entries assignments pair.1 block totalBlocks).map (fun successor => (block, successor))
    else
      edges) []

theorem assignBlocksAux_length (instructions : List FlowInstruction) (marks : List Bool)
    (index current : Nat) :
    (assignBlocksAux instructions marks index current).length = instructions.length := by
  induction instructions generalizing index current with
  | nil => simp [assignBlocksAux]
  | cons head tail ih => simp [assignBlocksAux, ih]

theorem block_assignments_length (instructions : List FlowInstruction) :
    (blockAssignments instructions).length = instructions.length := by
  simp [blockAssignments, assignBlocksAux_length]

theorem block_assignments_cover_instructions (instructions : List FlowInstruction) :
    ∀ index, index < instructions.length → (blockAssignments instructions)[index]?.isSome := by
  intro index within
  have lengthEquality := block_assignments_length instructions
  have withinAssigned : index < (blockAssignments instructions).length := by
    simpa [lengthEquality] using within
  apply Option.isSome_iff_exists.mpr
  exact ⟨
    (blockAssignments instructions)[index]'withinAssigned,
    List.getElem?_eq_some_iff.mpr ⟨withinAssigned, rfl⟩
  ⟩


theorem jump_target_included (entries : List (Nat × Nat)) (assignments : List Nat)
    (target targetIndex block totalBlocks : Nat)
    (found : lookupLabel entries target = some targetIndex)
    (valid : targetIndex < assignments.length) :
    assignments.getD targetIndex 0 ∈ successorsFor entries assignments ⟨.jump, target⟩ block totalBlocks := by
  simp [successorsFor, dedupePreserve, insertUnique, found, valid]

theorem jump_without_label_empty (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks : Nat)
    (missing : lookupLabel entries target = none) :
    successorsFor entries assignments ⟨.jump, target⟩ block totalBlocks = [] := by
  simp [successorsFor, dedupePreserve, missing]

theorem conditional_target_included (entries : List (Nat × Nat)) (assignments : List Nat)
    (target targetIndex block totalBlocks : Nat)
    (found : lookupLabel entries target = some targetIndex)
    (valid : targetIndex < assignments.length) :
    assignments.getD targetIndex 0 ∈ successorsFor entries assignments ⟨.conditionalJump, target⟩ block totalBlocks := by
  by_cases fallsThrough : block + 1 < totalBlocks
  · simp [successorsFor, dedupePreserve, insertUnique, found, valid, fallsThrough]
    by_cases same : block + 1 = assignments[targetIndex]
    · simp [same]
    · simp [same]
  · simp [successorsFor, dedupePreserve, insertUnique, found, valid, fallsThrough]

theorem conditional_without_label_only_fallthrough (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks successor : Nat)
    (missing : lookupLabel entries target = none) :
    successor ∈ successorsFor entries assignments ⟨.conditionalJump, target⟩ block totalBlocks → successor = block + 1 := by
  intro membership
  by_cases fallsThrough : block + 1 < totalBlocks
  · simp [successorsFor, dedupePreserve, insertUnique, missing, fallsThrough] at membership
    exact membership
  · simp [successorsFor, dedupePreserve, insertUnique, missing, fallsThrough] at membership

theorem non_branch_successor_is_only_fallthrough (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks successor : Nat) :
    successor ∈ successorsFor entries assignments ⟨.other, target⟩ block totalBlocks → successor = block + 1 := by
  intro membership
  by_cases fallsThrough : block + 1 < totalBlocks
  · simp [successorsFor, dedupePreserve, insertUnique, fallsThrough] at membership
    exact membership
  · simp [successorsFor, dedupePreserve, insertUnique, fallsThrough] at membership

theorem label_successor_is_only_fallthrough (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks successor : Nat) :
    successor ∈ successorsFor entries assignments ⟨.label, target⟩ block totalBlocks → successor = block + 1 := by
  intro membership
  by_cases fallsThrough : block + 1 < totalBlocks
  · simp [successorsFor, dedupePreserve, insertUnique, fallsThrough] at membership
    exact membership
  · simp [successorsFor, dedupePreserve, insertUnique, fallsThrough] at membership

theorem terminal_successors_empty (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks : Nat) :
    successorsFor entries assignments ⟨.terminal, target⟩ block totalBlocks = [] := by
  rfl

end ParserProofs.ControlFlowBlocks
