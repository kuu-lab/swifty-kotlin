/-
Record-shaped annotation use-site target routing for the generated scalar binding.
-/
import ParserProofs.AnnotationUseSiteTarget

namespace ParserProofs.Runtime.AnnotationUseSiteTarget

open ParserProofs.AnnotationUseSiteTarget

structure Input where
  category : UInt8
  target : UInt8

structure Result where
  site : UInt8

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

-- @describe scalar
def run (input : Input) : Result :=
  match decodeCategory input.category with
  | some category => ⟨encodeSite (resolve category (decodeTarget input.target))⟩
  | none => ⟨255⟩

end ParserProofs.Runtime.AnnotationUseSiteTarget
