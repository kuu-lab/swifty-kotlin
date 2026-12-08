import Std.Data.HashSet
import ParserProofs.InterpreterGraph

set_option warningAsError true

namespace ParserProofs.Runtime.InterpreterGraph

open ParserProofs.InterpreterGraph

structure ScanInput where
  bytes : ByteArray
  functionCount : UInt64
  entryIndex : UInt64

structure ScanResult where
  words : Array UInt64

private structure FastFunc where
  isSuspend : Bool
  instructions : Array Inst

private def parseFuncsFast (bytes : ByteArray) (functionCount : Nat) : Array FastFunc := Id.run do
  let total := bytes.size
  let mut pos : Nat := 0
  let mut funcs : Array FastFunc := Array.mkEmpty functionCount
  for _ in [0:functionCount] do
    if pos + 3 > total then
      break
    let flags := bytes.get! pos
    let countLo := bytes.get! (pos + 1)
    let countHi := bytes.get! (pos + 2)
    pos := pos + 3
    let instCount := countLo.toNat + countHi.toNat * 256
    let mut insts : Array Inst := Array.mkEmpty instCount
    for _ in [0:instCount] do
      if pos + 7 > total then
        break
      let action := (bytes.get! pos).toNat
      let target := (bytes.get! (pos + 1)).toNat + (bytes.get! (pos + 2)).toNat * 256
      let aux :=
        (bytes.get! (pos + 3)).toNat +
        (bytes.get! (pos + 4)).toNat * 256 +
        (bytes.get! (pos + 5)).toNat * 65536 +
        (bytes.get! (pos + 6)).toNat * 16777216
      pos := pos + 7
      insts := insts.push ⟨action, target, aux⟩
    funcs := funcs.push ⟨(flags.toNat % 2) == 1, insts⟩
  return funcs

private def analyzeFast (funcs : Array FastFunc) (entryIndex : Nat) : GraphResult := Id.run do
  let mut worklist : Array Nat := #[entryIndex]
  let mut visited : Std.HashSet Nat := ({} : Std.HashSet Nat).insert entryIndex
  for _ in [0:funcs.size + 1] do
    if worklist.isEmpty then
      return success
    let functionIndex := worklist.back!
    worklist := worklist.pop
    if h : functionIndex < funcs.size then
      let func := funcs[functionIndex]
      if func.isSuspend then
        return failure functionIndex 65535 6 0
      let mut instIdx : Nat := 0
      for inst in func.instructions do
        if inst.action == 0 then
          pure ()
        else if inst.action == 7 then
          let target := inst.target - 1
          if !visited.contains target then
            visited := visited.insert target
            worklist := worklist.push target
        else
          return failure functionIndex instIdx inst.action inst.aux
        instIdx := instIdx + 1
  return success

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let funcs := parseFuncsFast input.bytes input.functionCount.toNat
  let result := analyzeFast funcs input.entryIndex.toNat
  ⟨#[
    UInt64.ofNat result.status,
    UInt64.ofNat result.functionIndex,
    UInt64.ofNat result.instructionIndex,
    UInt64.ofNat result.reasonCode,
    UInt64.ofNat result.aux
  ]⟩

end ParserProofs.Runtime.InterpreterGraph
