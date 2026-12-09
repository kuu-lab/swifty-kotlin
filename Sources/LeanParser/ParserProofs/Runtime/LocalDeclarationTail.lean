import ParserProofs.Runtime.WhereClauseScans

set_option warningAsError true

namespace TypeArguments.FFI

structure LocalTypeAnnotation where
  startIndex : Nat
  endIndex : Nat
  diagnosticIndex : Nat
  deriving DecidableEq

structure LocalInitializer where
  markerIndex : Nat
  isDelegated : Bool
  deriving DecidableEq

structure LocalDeclarationTail where
  annotation : Option LocalTypeAnnotation := none
  initializer : Option LocalInitializer := none
  deriving DecidableEq

private def isInitializerMarker (kind : Kind) : Bool :=
  kind == .assign || kind == .byKeyword

private def isAnnotationHeadBoundary (kind : Kind) : Bool :=
  kind == .colon || kind == .assign || kind == .semicolon

private def scanLocalBoundary (input : Input) (start : Nat) (stop : Kind → Bool) : Nat :=
  scanTopLevelUntil input stop start {} (input.count - start)

private def localKindAt (input : Input) (index : Nat) : Kind :=
  if index < input.count then (input.get index).kind else .nonToken

private def scanLocalAnnotation (input : Input) (colon : Nat) : LocalTypeAnnotation :=
  let start := colon + 1
  let endIndex := scanLocalBoundary input start (fun kind => isInitializerMarker kind || kind == .semicolon)
  ⟨start, endIndex, if endIndex < input.count then endIndex else colon⟩

private def scanLocalInitializer (input : Input) (start : Nat) : Option LocalInitializer :=
  let marker := scanLocalBoundary input start isInitializerMarker
  if marker < input.count then some ⟨marker, localKindAt input marker == .byKeyword⟩ else none

def scanLocalDeclarationTail (input : Input) : LocalDeclarationTail :=
  let first := scanLocalBoundary input 0 (fun kind => isAnnotationHeadBoundary kind || kind == .byKeyword)
  match localKindAt input first with
  | .colon =>
    let annotation := scanLocalAnnotation input first
    ⟨some annotation, scanLocalInitializer input annotation.endIndex⟩
  | .assign => ⟨none, some ⟨first, false⟩⟩
  | .byKeyword =>
    let next := scanLocalBoundary input (first + 1) isAnnotationHeadBoundary
    let annotation := if localKindAt input next == .colon then some (scanLocalAnnotation input next) else none
    ⟨annotation, some ⟨first, true⟩⟩
  | .semicolon => ⟨none, scanLocalInitializer input (first + 1)⟩
  | _ => {}

private def localInput (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => { kind := kinds[index]?.getD .eof }⟩

example : scanLocalDeclarationTail (localInput
    [.colon, .identifier, .openAngle, .openParen, .identifier, .colon, .identifier,
      .closeParen, .identifier, .openAngle, .identifier, .closeAngle, .closeAngle, .byKeyword]) =
    ⟨some ⟨1, 13, 13⟩, some ⟨13, true⟩⟩ := by decide

example : scanLocalDeclarationTail (localInput [.colon, .semicolon, .assign]) =
    ⟨some ⟨1, 1, 1⟩, some ⟨2, false⟩⟩ := by decide

example : scanLocalDeclarationTail (localInput [.colon, .openAngle, .assign]) =
    ⟨some ⟨1, 3, 0⟩, none⟩ := by decide

example : scanLocalDeclarationTail (localInput [.byKeyword, .colon, .assign]) =
    ⟨some ⟨2, 2, 2⟩, some ⟨0, true⟩⟩ := by decide

@[extern "kswiftk_lean_write_local_declaration_tail"]
opaque writeLocalDeclarationTail (context annotationStart annotationEnd diagnosticIndex initializerMarker : USize) :
    IO Unit

@[export kswiftk_lean_local_declaration_tail]
def scanLocalDeclarationTailFrom (context count : USize) : IO UInt64 := do
  let plan := scanLocalDeclarationTail (callbackInput context count)
  let missing := count.toNat
  writeLocalDeclarationTail context
    (plan.annotation.map (·.startIndex) |>.getD missing).toUSize
    (plan.annotation.map (·.endIndex) |>.getD missing).toUSize
    (plan.annotation.map (·.diagnosticIndex) |>.getD missing).toUSize
    (plan.initializer.map (·.markerIndex) |>.getD missing).toUSize
  return if plan.initializer.any (·.isDelegated) then 1 else 0

end TypeArguments.FFI
