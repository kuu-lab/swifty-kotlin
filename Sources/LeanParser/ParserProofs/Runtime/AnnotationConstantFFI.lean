import ParserProofs.AnnotationConstant

set_option warningAsError true

namespace ParserProofs.Runtime.AnnotationConstantFFI

open ParserProofs.AnnotationConstant

@[extern "kswiftk_lean_annotation_constant_read_node"]
opaque readNode (context : USize) (id : UInt32) : IO UInt64

@[extern "kswiftk_lean_annotation_constant_read_argument"]
opaque readArgument (context : USize) (id : UInt32) (index : USize) : IO UInt32

private def symbolKind : UInt64 → SymbolKind
  | 1 => .field
  | 2 => .constructor
  | 3 => .classType
  | 4 => .interface
  | 5 => .object
  | 6 => .enumClass
  | 7 => .annotationClass
  | 8 => .typeAlias
  | _ => .other

def decodeNode (word : UInt64) : Node :=
  let kindAt := fun shift => symbolKind ((word >>> shift) &&& 15)
  let flagAt := fun shift => ((word >>> shift) &&& 1) != 0
  match word &&& 255 with
  | 1 => .folded
  | 2 => .nameRef (kindAt 8) (kindAt 12)
  | 3 => .callableRef (flagAt 24) (kindAt 8)
  | 4 => .call (kindAt 8) (kindAt 12) (kindAt 16) (kindAt 20)
      (flagAt 24) (flagAt 25) (word >>> 32).toNat
  | _ => .invalid

@[export kswiftk_lean_annotation_constant_compute]
def compute (context : USize) (root : UInt32) : IO UInt64 := do
  let accepted ← isConstant
    (fun id => return decodeNode (← readNode context id))
    (fun id index => readArgument context id (USize.ofNat index)) root
  return if accepted then 1 else 0

end ParserProofs.Runtime.AnnotationConstantFFI
