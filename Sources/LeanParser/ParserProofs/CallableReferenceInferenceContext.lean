import Std.Data.HashSet

namespace ParserProofs.CallableReferenceInferenceContext

structure Summary where
  contains : Bool := false
  directParameter : Option UInt64 := none
  postponed : Option UInt64 := none
  deriving Inhabited

def parameter (isInferenceParameter captured : Bool) (symbol : UInt64) : Summary :=
  { contains := isInferenceParameter && !captured
    directParameter := if isInferenceParameter then some symbol else none }

def function (inputContains : Bool) (result : Summary) : Summary :=
  { contains := inputContains || result.contains
    postponed := if inputContains then none else result.directParameter }

theorem postponed_iff_return_parameter_and_no_inference_input
    (inputContains : Bool) (result : Summary) (symbol : UInt64) :
    (function inputContains result).postponed = some symbol ↔
      inputContains = false ∧ result.directParameter = some symbol := by
  cases inputContains <;> simp [function]

theorem captured_parameter_is_only_visible_as_a_direct_return (symbol : UInt64) :
    (parameter true true symbol).contains = false ∧
      (function false (parameter true true symbol)).postponed = some symbol := by
  simp [parameter, function]

def summarize (nodes children : Array UInt64) (parameters : Std.HashSet UInt64) : Option Summary := do
  guard (nodes.size % 2 == 0)
  let mut summaries : Array Summary := #[]
  let mut childStart := 0
  for index in [:nodes.size / 2] do
    let tag := nodes[index * 2]!
    let payload := nodes[index * 2 + 1]!
    match tag with
    | 0 => summaries := summaries.push {}
    | 1 | 2 => summaries := summaries.push (parameter (parameters.contains payload) (tag == 2) payload)
    | 3 | 4 =>
      let childEnd := payload.toNat
      guard (childStart <= childEnd && childEnd <= children.size)
      guard (tag != 4 || childStart < childEnd)
      let inputEnd := if tag == 4 then childEnd - 1 else childEnd
      let mut contains := false
      for childIndex in [childStart:inputEnd] do
        let child ← summaries[children[childIndex]!.toNat]?
        contains := contains || child.contains
      let summary ← if tag == 4 then do
          let result ← summaries[children[inputEnd]!.toNat]?
          pure (function contains result)
        else pure { contains := contains }
      summaries := summaries.push summary
      childStart := childEnd
    | _ => none
  guard (childStart == children.size)
  summaries.back?

end ParserProofs.CallableReferenceInferenceContext
