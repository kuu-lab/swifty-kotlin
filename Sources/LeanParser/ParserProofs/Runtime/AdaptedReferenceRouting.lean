/-
Record-shaped adapted reference routing scan for the generated word binding.
Input words: [inputCount, paramCount, targetCells..., paramFlags...] as one
flat array (the original ABI layout); validation failures yield valid = 0.
-/
import ParserProofs.AdaptedReferenceRouting

namespace ParserProofs.Runtime.AdaptedReferenceRouting

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  routes : Array UInt64

def encodeKind : ParserProofs.RouteKind → UInt64
  | .missingDefault => 0
  | .varargSpread => 1
  | .varargArray => 2
  | .direct => 3
  | .unfilled => 4

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

-- @describe word
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 2 then ⟨0, #[]⟩ else
  let inputCountInputs := (inputAt values 0).toNat
  let paramCount := (inputAt values 1).toNat
  if values.size != 2 + inputCountInputs + paramCount then ⟨0, #[]⟩ else
  let targetOf := fun i =>
    let cell := inputAt values (2 + i)
    if cell == 0 then none else some (cell.toNat - 1)
  let hasDefaultAt := fun param =>
    inputAt values (2 + inputCountInputs + param) &&& 1 != 0
  let isVarargAt := fun param =>
    inputAt values (2 + inputCountInputs + param) &&& 2 != 0
  let routes := (List.range paramCount).map fun param =>
    encodeKind (ParserProofs.routeParam targetOf inputCountInputs hasDefaultAt isVarargAt param)
  ⟨1, routes.toArray⟩

end ParserProofs.Runtime.AdaptedReferenceRouting
