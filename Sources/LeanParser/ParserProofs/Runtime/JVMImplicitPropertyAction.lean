/-
Eligibility and emission action for implicit JVM member properties.
-/
namespace ParserProofs.Runtime.JVMImplicitPropertyAction

structure Input where
  propertyTag : UInt8
  javaClassDeclaration : UInt8
  receiverIsText : UInt8
  receiverIsChar : UInt8
  receiverIsArray : UInt8
  receiverIsMap : UInt8
  receiverIsCollection : UInt8

structure Result where
  decision : UInt8
  deriving DecidableEq

-- @describe scalar
def run (input : Input) : Result :=
  match input.propertyTag with
  | 1 => if input.javaClassDeclaration != 2 then ⟨1⟩ else ⟨0⟩
  | 2 => if input.receiverIsText == 1 then ⟨2⟩ else ⟨0⟩
  | 3 => if input.receiverIsChar == 1 then ⟨3⟩ else ⟨0⟩
  | 4 =>
      if input.receiverIsArray == 1 then ⟨4⟩
      else if input.receiverIsMap == 1 then ⟨5⟩
      else if input.receiverIsCollection == 1 then ⟨6⟩
      else ⟨0⟩
  | _ => ⟨0⟩

theorem canonical_or_unknown_java_class_is_rewritten :
    run ⟨1, 0, 0, 0, 0, 0, 0⟩ = ⟨1⟩ ∧
    run ⟨1, 1, 0, 0, 0, 0, 0⟩ = ⟨1⟩ := by decide

theorem unrelated_java_class_declaration_is_preserved :
    run ⟨1, 2, 0, 0, 0, 0, 0⟩ = ⟨0⟩ := by decide

theorem size_prefers_array_then_map_then_collection :
    run ⟨4, 0, 0, 0, 1, 1, 1⟩ = ⟨4⟩ ∧
    run ⟨4, 0, 0, 0, 0, 1, 1⟩ = ⟨5⟩ ∧
    run ⟨4, 0, 0, 0, 0, 0, 1⟩ = ⟨6⟩ := by decide

end ParserProofs.Runtime.JVMImplicitPropertyAction
