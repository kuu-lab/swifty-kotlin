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
  visited : List Nat
  worklist : List Nat
  deriving Repr, DecidableEq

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

def containsNat (values : List Nat) (needle : Nat) : Bool :=
  values.any (· == needle)

def success : GraphResult := ⟨1, 0, 0, 0, 0⟩
def failure (functionIndex instructionIndex reasonCode aux : Nat) : GraphResult :=
  ⟨0, functionIndex, instructionIndex, reasonCode, aux⟩

def remember (target : Nat) (state : ScanState) : ScanState :=
  if containsNat state.visited target then
    state
  else
    ⟨state.visited ++ [target], state.worklist ++ [target]⟩

def scanInstructions (functionIndex : Nat) : List Inst → Nat → ScanState → (ScanState × Option GraphResult)
  | [], _, state => (state, none)
  | inst :: rest, instructionIndex, state =>
    if inst.action == 0 then
      scanInstructions functionIndex rest (instructionIndex + 1) state
    else if inst.action == 7 then
      scanInstructions functionIndex rest (instructionIndex + 1) (remember (inst.target - 1) state)
    else
      (state, some (failure functionIndex instructionIndex inst.action inst.aux))

def visitGraph (funcs : List Func) (worklist visited : List Nat) : Nat → GraphResult
  | 0 => success
  | fuel + 1 =>
    match worklist.reverse with
    | [] => success
    | functionIndex :: reversedRest =>
      let remainingWorklist := reversedRest.reverse
      match nthFunc funcs functionIndex with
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
  visitGraph funcs [entryIndex] [entryIndex] (funcs.length + 1)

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
