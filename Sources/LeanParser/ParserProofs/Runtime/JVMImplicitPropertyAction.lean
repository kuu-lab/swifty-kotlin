/-
Eligibility and emission action for implicit JVM member properties.
-/
namespace ParserProofs.Runtime.JVMImplicitPropertyAction

structure Input where
  propertyTag : UInt8
  javaClassDeclaration : UInt8
  receiverIsText : Bool
  receiverIsChar : Bool
  receiverIsArray : Bool
  receiverIsMap : Bool
  receiverIsCollection : Bool

structure Result where
  decision : UInt8
  deriving DecidableEq

-- @describe scalar
def run (input : Input) : Result :=
  match input.propertyTag with
  | 1 => if input.javaClassDeclaration != 2 then ⟨1⟩ else ⟨0⟩
  | 2 => if input.receiverIsText then ⟨2⟩ else ⟨0⟩
  | 3 => if input.receiverIsChar then ⟨3⟩ else ⟨0⟩
  | 4 =>
      if input.receiverIsArray then ⟨4⟩
      else if input.receiverIsMap then ⟨5⟩
      else if input.receiverIsCollection then ⟨6⟩
      else ⟨0⟩
  | _ => ⟨0⟩

theorem canonical_or_unknown_java_class_is_rewritten :
    run ⟨1, 0, false, false, false, false, false⟩ = ⟨1⟩ ∧
    run ⟨1, 1, false, false, false, false, false⟩ = ⟨1⟩ := by decide

theorem unrelated_java_class_declaration_is_preserved :
    run ⟨1, 2, false, false, false, false, false⟩ = ⟨0⟩ := by decide

theorem size_prefers_array_then_map_then_collection :
    run ⟨4, 0, false, false, true, true, true⟩ = ⟨4⟩ ∧
    run ⟨4, 0, false, false, false, true, true⟩ = ⟨5⟩ ∧
    run ⟨4, 0, false, false, false, false, true⟩ = ⟨6⟩ := by decide

end ParserProofs.Runtime.JVMImplicitPropertyAction
