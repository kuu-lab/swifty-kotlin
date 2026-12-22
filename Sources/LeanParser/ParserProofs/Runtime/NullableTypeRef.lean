import ParserProofs.TypeReferenceSyntax

namespace ParserProofs.Runtime.NullableTypeRef

open ParserProofs.NullableTypeRef

structure ScanInput where
  leafKind : UInt8
  annotationDepth : UInt8
  grouped : Bool
  nullable : Bool
  isSuspend : Bool
  hasContextReceivers : Bool
  innerNullable : Bool
  innerSuspend : Bool

structure ScanResult where
  action : UInt8
  nullable : Bool
  isSuspend : Bool
  annotations : Array UInt64

private def actionCode : LeafAction → UInt8
  | .reject => 0
  | .reuseRoot => 1
  | .reuseLeaf => 2
  | .replaceLeaf => 3

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let kind : LeafKind := match input.leafKind with
    | 0 => .missing
    | 1 => .nullableType
    | _ => .intersection
  let modifiers : Modifiers :=
    ⟨input.grouped, input.nullable, input.isSuspend, input.hasContextReceivers⟩
  let depth := input.annotationDepth.toNat
  let action := leafAction modifiers kind depth input.innerNullable
  ⟨actionCode action, input.nullable || input.innerNullable, input.isSuspend || input.innerSuspend,
    (annotationOrder action depth).toArray.map UInt64.ofNat⟩

end ParserProofs.Runtime.NullableTypeRef
