import ParserProofs.Runtime.ParameterPrefixes
import ParserProofs.Runtime.TypeArgumentScans

namespace ParserProofs.Runtime.AnnotationHead

open TypeArguments.FFI

inductive UseSiteTarget where
  | absent
  | allowed (index : Nat)
  | invalid (index : Nat)
  deriving DecidableEq, Repr

structure Head where
  nameStart : Nat
  nameEnd : Nat
  useSiteTarget : UseSiteTarget
  deriving DecidableEq, Repr

def scan (input : Input) (start : Nat) (allowUseSiteTarget : Bool) : Option Head := do
  if (input.get start).kind != .at then none else
    let first := start + 1
    let nameStart := annotationName input first
    if !(input.get nameStart).identifierLike then none else
      let target := if nameStart == first then .absent
        else if allowUseSiteTarget then .allowed first else .invalid first
      some ⟨nameStart, endOfAnnotationName input nameStart, target⟩

theorem rejectedTargetKeepsName
    (opening : (input.get start).kind = .at)
    (target : (input.get (start + 1)).useSiteTarget = true)
    (colon : (input.get (start + 1 + 1)).kind = .colon)
    (name : (input.get (start + 1 + 2)).identifierLike = true) :
    scan input start false =
      some ⟨start + 1 + 2, endOfAnnotationName input (start + 1 + 2), .invalid (start + 1)⟩ := by
  simp [scan, opening, annotationNameSkipsUseSite target colon, name]

theorem missingNameRejectsHead
    (missing : (input.get (annotationName input (start + 1))).identifierLike = false) :
    scan input start allowUseSiteTarget = none := by
  by_cases opening : (input.get start).kind = .at <;> simp [scan, opening, missing]

@[extern "kswiftk_lean_emit_annotation_head"]
opaque emitHead (context nameStart nameEnd targetIndex invalidTargetIndex : USize) : IO Unit

@[export kswiftk_lean_annotation_head]
def scanFrom (context count start : USize) (allowUseSiteTarget : UInt8) : IO UInt64 := do
  if let some head := scan (callbackInput context count) start.toNat (allowUseSiteTarget != 0) then
    let (target, invalidTarget) := match head.useSiteTarget with
      | .absent => (0, 0)
      | .allowed index => (index.toUSize, 0)
      | .invalid index => (0, index.toUSize)
    emitHead context head.nameStart.toUSize head.nameEnd.toUSize target invalidTarget
  return 0

end ParserProofs.Runtime.AnnotationHead
