import ParserProofs.ProjectedReceiverVariance

namespace ParserProofs.Runtime.ProjectedReceiverVariance

open ParserProofs.ProjectedReceiverVariance

def shapeBit : SignatureShape → UInt8
  | .oneRegular => 0
  | .oneInlineOnly => 1
  | .twoRegular => 2
  | .twoInlineOnly => 3
  | .other => 4

def shapes : List SignatureShape := [.oneRegular, .oneInlineOnly, .twoRegular, .twoInlineOnly, .other]

def encodeRule (rule : Rule) : UInt8 :=
  shapes.foldl (fun mask shape => if rule.allows shape then mask ||| (1 <<< shapeBit shape) else mask) 0

theorem encoded_rule_agrees (rule : Rule) (shape : SignatureShape) :
    ((encodeRule rule >>> shapeBit shape) &&& 1 != 0) = rule.allows shape := by
  cases rule <;> cases shape <;> decide

def encodeOwner (owner : Owner) : String :=
  let (rule, names) := owner.rules
  String.intercalate " " (owner.name :: toString (encodeRule rule) :: names)

@[export kswiftk_lean_projected_receiver_variance_rules]
def rules (_ : Unit) : String :=
  String.intercalate "\n" (String.intercalate " " externalLinks :: Owner.all.map encodeOwner)

end ParserProofs.Runtime.ProjectedReceiverVariance
