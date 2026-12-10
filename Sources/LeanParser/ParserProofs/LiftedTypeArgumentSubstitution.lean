namespace ParserProofs.LiftedTypeArgumentSubstitution

inductive Argument where
  | invariant (type : UInt32)
  | out (type : UInt32)
  | «in» (type : UInt32)
  | star

private def assign : (Option UInt32 × Argument) → Option (UInt32 × UInt32)
  | (some typeVar, .invariant type) | (some typeVar, .out type) | (some typeVar, .«in» type) =>
      some (typeVar, type)
  | _ => none

def substitutions (variables : List (Option UInt32)) (arguments : List Argument) :
    List (UInt32 × UInt32) :=
  (variables.zip arguments).filterMap assign

@[simp] theorem no_variables (arguments : List Argument) :
    substitutions [] arguments = [] := by
  cases arguments <;> rfl

@[simp] theorem no_arguments (variables : List (Option UInt32)) :
    substitutions variables [] = [] := by
  cases variables <;> rfl

@[simp] theorem star_skips_its_slot (typeVar : Option UInt32)
    (variables : List (Option UInt32)) (arguments : List Argument) :
    substitutions (typeVar :: variables) (.star :: arguments) =
      substitutions variables arguments := by
  cases typeVar <;> rfl

@[simp] theorem missing_variable_skips_its_slot (argument : Argument)
    (variables : List (Option UInt32)) (arguments : List Argument) :
    substitutions (none :: variables) (argument :: arguments) =
      substitutions variables arguments := by
  rfl

theorem concrete_argument_assigns_its_variable (typeVar type : UInt32)
    (variables : List (Option UInt32)) (arguments : List Argument) :
    let expected := (typeVar, type) :: substitutions variables arguments
    substitutions (some typeVar :: variables) (.invariant type :: arguments) = expected ∧
    substitutions (some typeVar :: variables) (.out type :: arguments) = expected ∧
    substitutions (some typeVar :: variables) (.«in» type :: arguments) = expected := by
  exact ⟨rfl, rfl, rfl⟩

end ParserProofs.LiftedTypeArgumentSubstitution
