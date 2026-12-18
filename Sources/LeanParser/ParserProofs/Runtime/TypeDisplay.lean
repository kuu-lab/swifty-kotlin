import ParserProofs.TypeAliasToDisplay
import ParserProofs.GeneratedEnumCodes

namespace ParserProofs.Runtime.TypeDisplay

open ParserProofs.TypeDisplay
open ParserProofs.GeneratedEnumCodes

def decodeForm : Nat → Option Form
  | 0 => some .error
  | 1 => some .unit
  | 2 => some .builtin
  | 3 => some .name
  | 4 => some .nominal
  | 5 => some .function
  | 6 => some .intersection
  | 7 => some .kClass
  | 8 => some .covariant
  | 9 => some .contravariant
  | 10 => some .star
  | _ => none

def decodeNullability (tag : Nat) : Option Nullability :=
  if tag == nullabilityNonNull then some .nonNull
  else if tag == nullabilityNullable then some .nullable
  else if tag == nullabilityPlatformType then some .platform
  else none

/- Each postorder node consumes its name bytes and replaces its children on the stack.
   The row holds form, style, nullability, name byte count, child count, context count,
   receiver presence and suspend status. Names are concatenated UTF-8 in row order. -/
@[export kswiftk_lean_type_display_compute]
def render (nodes : Array Nat) (names : ByteArray) : Option String := do
  let width := 8
  if nodes.size % width != 0 then return ← none
  let mut stack : Array String := #[]
  let mut nameStart := 0
  for index in [0:nodes.size / width] do
    let row := index * width
    let form ← decodeForm (nodes[row]?.getD 0)
    let style := if nodes[row + 1]? == some 1 then Style.reflection else Style.diagnostic
    let nullability ← decodeNullability (nodes[row + 2]?.getD 0)
    let nameEnd := nameStart + nodes[row + 3]?.getD 0
    let childCount := nodes[row + 4]?.getD 0
    if nameEnd > names.size || childCount > stack.size then return ← none
    let name ← String.fromUTF8? (names.extract nameStart nameEnd)
    let childStart := stack.size - childCount
    let rendered ← format form style nullability name (stack.extract childStart)
      (nodes[row + 5]?.getD 0) (nodes[row + 6]? == some 1) (nodes[row + 7]? == some 1)
    stack := (stack.shrink childStart).push rendered
    nameStart := nameEnd
  if stack.size != 1 || nameStart != names.size then none else stack[0]?

end ParserProofs.Runtime.TypeDisplay
