import Init.Data.List.Find
import Init.Omega

namespace ParserProofs.JVMJDKPackageBoundary

def packagePrefixLength (uppercase : List Bool) : Nat :=
  match uppercase.dropLast with
  | _ :: _ :: candidates => 2 + candidates.findIdx id
  | _ => 0

theorem fewerThanThreeComponents (uppercase : List Bool) (h : uppercase.length < 3) :
    packagePrefixLength uppercase = 0 := by
  match uppercase with
  | [] | [_] | [_, _] => rfl
  | _ :: _ :: _ :: _ =>
    simp only [List.length_cons] at h
    omega

theorem scanningTheTerminalCannotChangeTheBoundary (first second terminal : Bool)
    (middle : List Bool) :
    packagePrefixLength ((first :: second :: middle) ++ [terminal]) =
      2 + min ((middle ++ [terminal]).findIdx id) middle.length := by
  have terminalDrop : [terminal].dropLast = [] := rfl
  simp only [packagePrefixLength, List.dropLast_append_of_ne_nil (by simp : [terminal] ≠ []),
    terminalDrop, List.append_nil, List.findIdx_append]
  have middleBound := List.findIdx_le_length (p := id) (xs := middle)
  split <;> omega

end ParserProofs.JVMJDKPackageBoundary
