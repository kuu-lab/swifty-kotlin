set_option warningAsError true

namespace ParserProofs.KClassMemberCall

inductive Receiver where
  | classLiteral
  | value
  deriving Repr, DecidableEq

inductive Member where
  | other
  | java
  | js
  | javaClass
  | properties
  | objectInstance
  | sealedSubclasses
  | constructors
  | isInstance
  deriving Repr, DecidableEq

inductive Projection where
  | invariant
  | out
  | contravariant
  | star
  | unknown
  deriving Repr, DecidableEq

inductive Action where
  | ordinary
  | java
  | js
  | javaClass
  | properties
  | objectInstance
  | sealedSubclasses
  | constructors
  | isInstance
  deriving Repr, DecidableEq

inductive ArgumentType where
  | receiverArgument
  | any
  deriving Repr, DecidableEq

structure Plan where
  action : Action
  argumentType : ArgumentType
  deriving Repr, DecidableEq

def action (receiver : Receiver) (member : Member) (argumentCount : UInt8)
    (receiverNonNull : Bool) (projection : Projection) : Action :=
  match receiver, member with
  | _, .java => if argumentCount == 0 then .java else .ordinary
  | _, .js => if argumentCount == 0 then .js else .ordinary
  | _, .javaClass => if argumentCount == 0 then .javaClass else .ordinary
  | _, .properties => if argumentCount == 0 then .properties else .ordinary
  | _, .objectInstance => if argumentCount == 0 then .objectInstance else .ordinary
  | _, .sealedSubclasses => if argumentCount == 0 then .sealedSubclasses else .ordinary
  | _, .constructors => if argumentCount == 0 then .constructors else .ordinary
  | .value, .isInstance =>
      if argumentCount == 1 && receiverNonNull && projection == .invariant then .isInstance else .ordinary
  | _, _ => .ordinary

def argumentType (receiver : Receiver) (projection : Projection) (selected : Action) : ArgumentType :=
  match selected with
  | .objectInstance | .sealedSubclasses | .constructors =>
      if receiver == .value && projection == .contravariant then .any else .receiverArgument
  | _ => .receiverArgument

def plan (receiver : Receiver) (member : Member) (argumentCount : UInt8)
    (receiverNonNull : Bool) (projection : Projection) : Plan :=
  let selected := action receiver member argumentCount receiverNonNull projection
  ⟨selected, argumentType receiver projection selected⟩

theorem classLiteralIsInstanceUsesOrdinaryResolution (count : UInt8) (nonNull : Bool)
    (projection : Projection) :
    action .classLiteral .isInstance count nonNull projection = .ordinary := rfl

theorem valueIsInstanceRequiresOneArgumentNonnullInvariant :
    action .value .isInstance 1 true .invariant = .isInstance := rfl

theorem valueIsInstanceRejectsNullabilityAndProjection :
    action .value .isInstance 1 false .invariant = .ordinary ∧
    action .value .isInstance 1 true .out = .ordinary ∧
    action .value .isInstance 1 true .contravariant = .ordinary ∧
    action .value .isInstance 1 true .star = .ordinary := by
  exact ⟨rfl, rfl, rfl, rfl⟩

theorem nativePropertiesKeepReadProjectionExceptContravariant :
    plan .value .objectInstance 0 true .out = ⟨.objectInstance, .receiverArgument⟩ ∧
    plan .value .objectInstance 0 true .contravariant = ⟨.objectInstance, .any⟩ ∧
    plan .value .sealedSubclasses 0 true .contravariant = ⟨.sealedSubclasses, .any⟩ ∧
    plan .value .constructors 0 true .contravariant = ⟨.constructors, .any⟩ := by
  exact ⟨rfl, rfl, rfl, rfl⟩

theorem nonzeroPropertyArgumentsUseOrdinaryResolution (count : UInt8) (nonzero : count != 0)
    (receiver : Receiver) (member : Member) (nonNull : Bool) (projection : Projection) :
    (member = .java ∨ member = .js ∨ member = .javaClass ∨ member = .properties ∨
      member = .objectInstance ∨ member = .sealedSubclasses ∨ member = .constructors) →
    action receiver member count nonNull projection = .ordinary := by
  intro memberIsProperty
  cases member <;> simp_all [action]

end ParserProofs.KClassMemberCall
