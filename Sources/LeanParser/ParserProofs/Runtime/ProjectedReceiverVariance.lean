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

def rules : String :=
  String.intercalate "\n" (String.intercalate " " externalLinks :: Owner.all.map encodeOwner)

structure Input where
  expectedCount : UInt64

structure Result where
  bytes : Array UInt64

-- @describe word ParserProofs.Runtime.ProjectedReceiverVariance.run
def run (input : Input) : Result :=
  let bytes := rules.toUTF8.data
  if input.expectedCount.toNat == bytes.size then ⟨bytes.map UInt8.toUInt64⟩ else ⟨#[]⟩

end ParserProofs.Runtime.ProjectedReceiverVariance

namespace ParserProofs.Runtime.ProjectedReceiverVarianceSize

structure Input where
  limit : UInt64

structure Result where
  count : UInt32

-- @describe scalar ParserProofs.Runtime.ProjectedReceiverVarianceSize.run
def run (input : Input) : Result :=
  let count := ParserProofs.Runtime.ProjectedReceiverVariance.rules.utf8ByteSize
  if count ≤ input.limit.toNat && count < 4294967296 then ⟨UInt32.ofNat count⟩ else ⟨0⟩

end ParserProofs.Runtime.ProjectedReceiverVarianceSize
