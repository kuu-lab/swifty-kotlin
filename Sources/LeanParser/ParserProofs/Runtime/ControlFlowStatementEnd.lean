import ParserProofs.Runtime.TypeArgumentScans

namespace ParserProofs.Runtime.ControlFlowStatementEnd

open TypeArguments.FFI

def pendingIfsAfter (depth : GroupDepth) (kind : Kind) (pendingIfs : Nat) : Nat :=
  if depth.isNested then pendingIfs
  else match kind with
    | .ifKeyword => pendingIfs + 1
    | .elseKeyword => pendingIfs - 1
    | _ => pendingIfs

def scan (read : Nat → Kind) (index : Nat) (depth : GroupDepth) (pendingIfs : Nat) :
    Nat → Nat
  | 0 => index
  | fuel + 1 =>
    let kind := read index
    if !depth.isNested && kind == .elseKeyword && pendingIfs == 0 then index
    else scan read (index + 1) (depth.step kind) (pendingIfsAfter depth kind pendingIfs) fuel

theorem scanBounds (read : Nat → Kind) (index : Nat) (depth : GroupDepth)
    (pendingIfs fuel : Nat) :
    index ≤ scan read index depth pendingIfs fuel ∧
    scan read index depth pendingIfs fuel ≤ index + fuel := by
  induction fuel generalizing index depth pendingIfs with
  | zero => simp [scan]
  | succ fuel ih =>
    simp only [scan]
    split
    · omega
    · have bounds := ih (index + 1) (depth.step (read index))
          (pendingIfsAfter depth (read index) pendingIfs)
      exact ⟨by omega, by omega⟩

structure Input where
  tokens : Array UInt64

structure Result where
  endIndex : UInt64

-- @describe word
def run (input : Input) : Result :=
  let read i := decodeKind (input.tokens[i]?.getD 0).toUInt8
  ⟨(scan read 0 {} 0 input.tokens.size).toUInt64⟩

end ParserProofs.Runtime.ControlFlowStatementEnd
