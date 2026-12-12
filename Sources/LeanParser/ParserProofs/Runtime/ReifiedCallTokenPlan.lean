import ParserProofs.ReifiedCallTokenPlan

namespace ParserProofs.Runtime.ReifiedCallTokenPlan

open ParserProofs.ReifiedCallTokenPlan

structure ScanInput where
  facts : Array UInt64
  runtimeBridge : Bool
  legacyABI : Bool

structure ScanResult where
  words : Array UInt64

def decodeShape (raw : UInt64) : SourceShape :=
  match raw.toNat with
  | 1 => .typeParameter
  | 2 => .anyIntersection
  | _ => .concrete

def tokenCode : TokenAction → UInt64
  | .encodeArgument => 0
  | .forwardParameter => 1
  | .forwardNullableParameter => 2
  | .encodeAny => 3

def componentCode : ComponentAction → UInt64
  | .omit => 0
  | .argument => 1
  | .typeParameter => 2
  | .any => 3

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  if input.facts.size % 3 != 0 then return ⟨#[]⟩
  let arguments := (List.range (input.facts.size / 3)).map fun index =>
    let offset := index * 3
    {
      shape := decodeShape input.facts[offset]!
      parameterReified := input.facts[offset + 1]! == 1
      parameterNullable := input.facts[offset + 2]! == 1
    }
  let plans := plan input.runtimeBridge input.legacyABI arguments.toArray
  let words := plans.foldl (init := #[]) fun result argument =>
    (result.push (tokenCode argument.token)).push (componentCode argument.component)
  return ⟨words⟩

end ParserProofs.Runtime.ReifiedCallTokenPlan
