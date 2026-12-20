import Init.Omega

namespace ParserProofs.BatchManifest

structure FieldRange where
  start : Nat
  endExclusive : Nat
  deriving DecidableEq, Repr

structure Job where
  stdout : FieldRange
  stderr : FieldRange
  exitCode : FieldRange
  firstArgument : FieldRange
  remainingArguments : List FieldRange
  deriving DecidableEq, Repr

def jobFromFields : List FieldRange → Option Job
  | stdout :: stderr :: exitCode :: firstArgument :: remainingArguments =>
    some ⟨stdout, stderr, exitCode, firstArgument, remainingArguments⟩
  | _ => none

private def finishRecord
    (jobs : Array Job) (fields : Array FieldRange) (start stop : Nat) : Array Job :=
  match jobFromFields (fields.push ⟨start, stop⟩).toList with
  | some job => jobs.push job
  | none => jobs

def parse (graphemes : ByteArray) : Array Job := Id.run do
  let mut jobs := #[]
  let mut fields := #[]
  let mut start := 0
  for pos in [0:graphemes.size] do
    match graphemes[pos]! with
    | 0x09 =>
      fields := fields.push ⟨start, pos⟩
      start := pos + 1
    | 0x0a =>
      jobs := finishRecord jobs fields start pos
      fields := #[]
      start := pos + 1
    | _ => pure ()
  return finishRecord jobs fields start graphemes.size

theorem fewerThanFourFields (fields : List FieldRange) (h : fields.length < 4) :
    jobFromFields fields = none := by
  match fields with
  | [] | [_] | [_, _] | [_, _, _] => rfl
  | _ :: _ :: _ :: _ :: _ =>
    simp only [List.length_cons] at h
    omega

theorem keepsEmptyFieldsAndSkipsShortRecords :
    parse "\nshort\trow\n\t\t\t\nA\tB\tC\tD\t".toUTF8 =
      #[⟨⟨11, 11⟩, ⟨12, 12⟩, ⟨13, 13⟩, ⟨14, 14⟩, []⟩,
        ⟨⟨15, 16⟩, ⟨17, 18⟩, ⟨19, 20⟩, ⟨21, 22⟩, [⟨23, 23⟩]⟩] := by
  decide +kernel

end ParserProofs.BatchManifest
