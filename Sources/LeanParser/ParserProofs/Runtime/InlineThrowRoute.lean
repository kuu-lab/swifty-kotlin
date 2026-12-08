/-
Record-shaped inline throw routing scan for the generated word binding.
Input: count, then per-instruction tag. Output: per-instruction action tag.
-/
import ParserProofs.InlineThrowRoute

namespace ParserProofs.Runtime.InlineThrowRoute

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  actions : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def instrOfUInt64 : UInt64 → ThrowInstr
  | 1 => .beginGuard
  | 2 => .endGuard
  | 3 => .callUnprotected
  | 4 => .virtualUnprotected
  | 5 => .rethrow
  | _ => .other

private def actionToUInt64 : RouteAction → UInt64
  | .pass => 0
  | .routeCall => 1
  | .routeRethrow => 2

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let instructions := (List.range count).map fun index => instrOfUInt64 (wordAt words (1 + index))
  let actions := routeScan instructions 0
  ⟨if valid then 1 else 0, (actions.map actionToUInt64).toArray⟩

end ParserProofs.Runtime.InlineThrowRoute
