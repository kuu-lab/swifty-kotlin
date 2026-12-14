namespace ParserProofs.ComposeLoweringPlan

inductive Instruction where
  | other
  | beginBlock
  | direct (composable currentComposer hasResult : Bool)
  | virtual (composable : Bool)

inductive ComposerSource where
  | injected
  | explicit
  | null

inductive Rewrite where
  | keep
  | appendArguments
  | copyComposer
  | drop
  deriving BEq

structure Preamble where
  index : Nat
  composer : ComposerSource

structure Plan where
  preamble : Option Preamble
  rewrites : Array Rewrite

def selectComposer (injected explicit : Bool) : ComposerSource :=
  if injected then .injected else if explicit then .explicit else .null

def rewrite : Instruction → Rewrite
  | .direct _ true hasResult => if hasResult then .copyComposer else .drop
  | .direct true false _ | .virtual true => .appendArguments
  | _ => .keep

def rewriteAt (preamble index : Nat) (instruction : Instruction) : Rewrite :=
  if preamble ≤ index then rewrite instruction else .keep

def plan (instructions : Array Instruction) (injected explicit : Bool) : Plan :=
  if instructions.any (fun instruction => rewrite instruction != .keep) then
    let firstBlock := instructions.findIdx? fun
      | .beginBlock => true
      | _ => false
    let index := (firstBlock.map (· + 1)).getD 0
    ⟨some ⟨index, selectComposer injected explicit⟩, instructions.mapIdx (rewriteAt index)⟩
  else
    ⟨none, #[]⟩

theorem rewrites_keep_instructions_before_preamble (instruction : Instruction)
    (index preamble : Nat) (before : index < preamble) :
    rewriteAt preamble index instruction = .keep := by
  simp [rewriteAt, Nat.not_le.mpr before]

theorem no_preamble_without_a_candidate (instructions : Array Instruction)
    (injected explicit : Bool)
    (noCandidate : instructions.any (fun instruction => rewrite instruction != .keep) = false) :
    (plan instructions injected explicit).preamble = none := by
  simp [plan, noCandidate]

end ParserProofs.ComposeLoweringPlan
