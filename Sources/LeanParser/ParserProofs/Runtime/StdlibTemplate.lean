/-
Record-shaped stdlib template expansion scan for the generated scan binding.
Lines are flat 19-word records (cls, typeCount, 16 type slots, flags).
Output: status/line/reason fixed with (role, mask, kind) triples flattened
in the trailing array on success.
-/
import ParserProofs.StdlibTemplate

namespace ParserProofs.Runtime.StdlibTemplate

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  line : UInt64
  reason : UInt64
  triples : Array UInt64

private def decodeLines (words : Array UInt64) : List STLine :=
  let count := words.size / 19
  (List.range count).map fun i =>
    let base := i * 19
    let typeCount := (words[base + 1]!).toNat
    let types := ((List.range 16).toArray.filterMap fun j =>
      if j < typeCount then some (words[base + 2 + j]!).toNat else none)
    ⟨words[base]!.toNat, typeCount, types, (words[base + 18]!).toNat⟩

private def reasonCode : Nat → Nat := id

-- @describe word
def run (input : Input) : Result :=
  match stScan (decodeLines input.words) with
  | .inl plan =>
    let triples := ((List.range plan.roles.length).flatMap fun i =>
      let (m, k) := plan.conds[i]!
      [UInt64.ofNat plan.roles[i]!, UInt64.ofNat m, UInt64.ofNat k]).toArray
    ⟨1, 0, 0, triples⟩
  | .inr e =>
    match e with
    | .eofMissingSections => ⟨0, 0, 11, #[]⟩
    | .eofUnterminated => ⟨0, 0, 12, #[]⟩
    | .at line reason => ⟨0, UInt64.ofNat line, UInt64.ofNat (reasonCode reason), #[]⟩

end ParserProofs.Runtime.StdlibTemplate
