import Std.Data.HashSet
import ParserProofs.NativeSourceLocationPlan

open ParserProofs.NativeSourceLocationPlan

private def functionPosition : SourcePosition := ⟨1, 20⟩
private def firstInstructionPosition : SourcePosition := ⟨2, 4⟩

example :
    let input : Input := {
      bodyCount := 1
      sourceManagerAvailable := true
      functionRange := some functionPosition
      instructionRanges := #[some firstInstructionPosition]
      debugFileIDs := Std.HashSet.ofList [1, 2]
    }
    let result := plan input
    result.functionPosition = .function ∧ result.functionFile = .function ∧
      result.instructions[0]!.debugPosition = .instruction ∧
      result.instructions[0]!.localVariablePosition = .instruction ∧
      result.instructions[0]!.runtimeStackTracePosition = .instruction ∧
      result.instructions[0]!.localVariableFile = .instruction := by
  native_decide

example :
    let input : Input := {
      bodyCount := 2
      sourceManagerAvailable := true
      functionRange := some functionPosition
      instructionRanges := #[some firstInstructionPosition]
      debugFileIDs := Std.HashSet.ofList [1, 2]
    }
    let result := plan input
    result.instructions[0]!.debugPosition = .function ∧
      result.instructions[0]!.localVariablePosition = .function ∧
      result.instructions[0]!.runtimeStackTracePosition = .none ∧
      result.instructions[0]!.localVariableFile = .defaultFile := by
  native_decide

example :
    let input : Input := {
      bodyCount := 1
      sourceManagerAvailable := false
      functionRange := some functionPosition
      instructionRanges := #[some firstInstructionPosition]
      debugFileIDs := Std.HashSet.ofList [1, 2]
    }
    let result := plan input
    result.functionPosition = .none ∧ result.functionFile = .defaultFile ∧
      result.instructions[0]!.debugPosition = .none ∧
      result.instructions[0]!.localVariablePosition = .none ∧
      result.instructions[0]!.runtimeStackTracePosition = .none ∧
      result.instructions[0]!.localVariableFile = .instruction := by
  native_decide

example :
    let input : Input := {
      bodyCount := 1
      sourceManagerAvailable := true
      functionRange := some functionPosition
      instructionRanges := #[some firstInstructionPosition]
      debugFileIDs := Std.HashSet.ofList [2]
    }
    let result := plan input
    result.functionFile = .defaultFile ∧
      result.instructions[0]!.localVariableFile = .instruction := by
  native_decide
