import ParserProofs.AnnotationUseSiteTarget

set_option warningAsError true

namespace ParserProofs.Runtime.AnnotationUseSiteTargetFFI

open ParserProofs.AnnotationUseSiteTarget

-- The tags are shared with the Swift LeanParser binding.
def decodeCategory : UInt8 → Option Category
  | 0 => some .classLike
  | 1 => some .function
  | 2 => some .property
  | 3 => some .typeAlias
  | 4 => some .enumEntry
  | _ => none

def decodeTarget : UInt8 → Target
  | 1 => .property
  | 2 => .field
  | 3 => .delegate
  | 4 => .get
  | 5 => .set
  | 6 => .receiver
  | _ => .unsupported

def encodeSite : Option Site → UInt8
  | none => 0
  | some .property => 1
  | some .field => 2
  | some .delegate => 3
  | some .getter => 4
  | some .setter => 5
  | some .extensionReceiver => 6

@[export kswiftk_lean_parser_explicit_annotation_usage_site]
def route (category target : UInt8) : UInt8 :=
  match decodeCategory category with
  | some category => encodeSite (resolve category (decodeTarget target))
  | none => 255

end ParserProofs.Runtime.AnnotationUseSiteTargetFFI
