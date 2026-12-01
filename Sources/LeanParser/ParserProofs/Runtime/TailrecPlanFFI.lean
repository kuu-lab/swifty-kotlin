import ParserProofs.TailrecPlan

set_option warningAsError true

namespace ParserProofs.Runtime.TailrecPlanFFI

open ParserProofs.TailrecPlan

@[extern "kswiftk_lean_tailrec_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_tailrec_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def missing : UInt64 := 18446744073709551615

private def optionalID (word : UInt64) : Option UInt64 :=
  if word == missing then none else some word

private def decodeInstruction (tag a b : UInt64) : Instruction :=
  match tag.toNat with
  | 1 => .boundary
  | 2 => .nop
  | 3 => .jump a.toNat
  | 4 => .copy a b
  | 5 => .unit a
  | 6 => .unbox a b
  | 7 => .checkThrown a b.toNat
  | 8 => .returnValue a (b == 1)
  | 9 => .returnUnit
  | 10 => .rethrow a
  | _ => .other

@[export kswiftk_lean_tailrec_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let read := fun index : Nat => readInput context (UInt64.ofNat index)
  let count := inputCount.toNat
  if count < 4 then return missing
  let bodyCount := (read 3).toNat
  let bodyEnd := 4 + 3 * bodyCount
  if bodyEnd > count then return missing
  let mut body := #[]
  let mut cursor := 4
  while cursor < bodyEnd do
    body := body.push (decodeInstruction (read cursor) (read (cursor + 1)) (read (cursor + 2)))
    cursor := cursor + 3
  let mut calls := []
  while cursor < count do
    let maskStart := cursor + 7
    if maskStart > count then return missing
    let index := (read cursor).toNat
    let maskEnd := maskStart + (read (cursor + 6)).toNat
    if index >= bodyCount || maskEnd > count then return missing
    let mut masks := []
    for offset in [maskStart:maskEnd] do
      masks := read offset :: masks
    calls := {
      index
      callee := optionalID (read (cursor + 1))
      argumentCount := (read (cursor + 2)).toNat
      result := optionalID (read (cursor + 3))
      thrownResult := optionalID (read (cursor + 4))
      resultMatchesReturnType := read (cursor + 5) == 1
      defaultMasks := masks.reverse
    } :: calls
    cursor := maskEnd

  let plan := planCalls body (read 0) (read 1) (read 2).toNat calls.reverse
  let mut written := 0
  for (index, arguments) in plan do
    writeOutput context (UInt64.ofNat written) (UInt64.ofNat index)
    writeOutput context (UInt64.ofNat (written + 1)) (UInt64.ofNat arguments.snapshots.length)
    written := written + 2
    for slot in arguments.snapshots ++ arguments.writes do
      writeOutput context (UInt64.ofNat written) (UInt64.ofNat slot)
      written := written + 1
  return UInt64.ofNat written

end ParserProofs.Runtime.TailrecPlanFFI
