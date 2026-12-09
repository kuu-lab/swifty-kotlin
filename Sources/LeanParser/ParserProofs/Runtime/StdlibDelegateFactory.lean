import ParserProofs.StdlibDelegateFactory

namespace ParserProofs.Runtime.StdlibDelegateFactory

open ParserProofs.StdlibDelegateFactory

structure Input where
  shape : UInt8
  name : UInt32
  lazyName : UInt32
  observableName : UInt32
  vetoableName : UInt32
  notNullName : UInt32

structure Result where
  kind : UInt8

private def decodeShape : UInt8 → Shape
  | 1 => .bareName
  | 2 => .bareCall
  | 3 => .memberCall
  | 4 => .callOfMember
  | _ => .other

private def namedKind (input : Input) : Kind :=
  if input.name == input.lazyName then .lazy
  else if input.name == input.observableName then .observable
  else if input.name == input.vetoableName then .vetoable
  else if input.name == input.notNullName then .notNull
  else .custom

private def encodeKind : Kind → UInt8
  | .custom => 0
  | .lazy => 1
  | .observable => 2
  | .vetoable => 3
  | .notNull => 4

-- @describe scalar
def run (input : Input) : Result :=
  ⟨encodeKind (select (decodeShape input.shape) (namedKind input))⟩

end ParserProofs.Runtime.StdlibDelegateFactory
