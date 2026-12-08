/-
Record-shaped explicit type arguments scan for the generated scan binding.
Input tokens are flat (class, width) pairs. Output positions are flattened
into the trailing array; status 0 = failure, 1 = success.
-/
import ParserProofs.ExplicitTypeArgsScan

namespace ParserProofs.Runtime.ExplicitTypeArgsScan

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  status : UInt64
  consumed : UInt64
  positions : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let flat := input.tokens.toList.map UInt64.toNat
  let rec buildPairs (rest : List Nat) (acc : List (Nat × Nat)) : List (Nat × Nat) :=
    match rest with
    | c :: w :: tail => buildPairs tail ((c, w) :: acc)
    | _ => acc.reverse
  let tokens := buildPairs flat []
  match etScan tokens with
  | .failure => ⟨0, 0, #[]⟩
  | .success consumed positions =>
    ⟨1, UInt64.ofNat consumed, positions.foldl (fun acc p => acc.push (UInt64.ofNat p)) #[]⟩

end ParserProofs.Runtime.ExplicitTypeArgsScan
