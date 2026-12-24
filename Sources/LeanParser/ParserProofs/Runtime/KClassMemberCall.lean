import ParserProofs.ReflectionTypePlanning

namespace ParserProofs.Runtime.KClassMemberCall

open ParserProofs.KClassMemberCall

structure Input where
  receiver : UInt8
  member : UInt8
  argumentCount : UInt8
  projection : UInt8
  receiverNonNull : UInt8

structure Result where
  action : UInt8
  argumentType : UInt8

private def decodeReceiver : UInt8 → Option Receiver
  | 0 => some .classLiteral
  | 1 => some .value
  | _ => none

private def decodeMember : UInt8 → Option Member
  | 0 => some .other
  | 1 => some .java
  | 2 => some .js
  | 3 => some .javaClass
  | 4 => some .properties
  | 5 => some .objectInstance
  | 6 => some .sealedSubclasses
  | 7 => some .constructors
  | 8 => some .isInstance
  | _ => none

private def decodeProjection : UInt8 → Option Projection
  | 0 => some .invariant
  | 1 => some .out
  | 2 => some .contravariant
  | 3 => some .star
  | 4 => some .unknown
  | _ => none

private def decodeFlag : UInt8 → Option Bool
  | 0 => some false
  | 1 => some true
  | _ => none

private def actionTag : Action → UInt8
  | .ordinary => 0
  | .java => 1
  | .js => 2
  | .javaClass => 3
  | .properties => 4
  | .objectInstance => 5
  | .sealedSubclasses => 6
  | .constructors => 7
  | .isInstance => 8

private def argumentTypeTag : ArgumentType → UInt8
  | .receiverArgument => 0
  | .any => 1

-- @describe scalar
def run (input : Input) : Result :=
  match decodeReceiver input.receiver, decodeMember input.member,
      decodeProjection input.projection, decodeFlag input.receiverNonNull with
  | some receiver, some member, some projection, some receiverNonNull =>
      let result := plan receiver member input.argumentCount receiverNonNull projection
      ⟨actionTag result.action, argumentTypeTag result.argumentType⟩
  | _, _, _, _ => ⟨255, 255⟩

end ParserProofs.Runtime.KClassMemberCall
