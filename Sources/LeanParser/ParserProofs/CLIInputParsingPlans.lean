import Init.Omega

section

/- Original module: CLITargetTriple. -/

namespace ParserProofs.CLITargetTriple

inductive ParseResult where
  | invalid
  | wasi
  | js
  | components (archEnd vendorEnd osEnd versionEnd : Nat)
  deriving BEq

private def matchesAlias (input : ByteArray) (aliases : List String) : Bool :=
  aliases.any fun alias => input.data == alias.toUTF8.data

private def firstHyphens (input : ByteArray) : List Nat := Id.run do
  let mut offsets := #[]
  for h : index in [:input.size] do
    if input[index]'h.upper == '-'.toUInt8 then
      offsets := offsets.push index
      if offsets.size == 4 then break
  return offsets.toList

def parse (input : ByteArray) : ParseResult :=
  if matchesAlias input [
    "wasm32-wasi", "wasm-wasi", "wasm32-unknown-wasi",
    "wasm32-wasip1", "wasm32-unknown-wasip1"
  ] then .wasi
  else if matchesAlias input ["wasm-js", "wasm32-js", "wasm32-unknown-js", "wasm32-web"] then .js
  else
    match firstHyphens input with
    | first :: second :: rest =>
      .components first second (rest[0]?.getD input.size) (rest[1]?.getD input.size)
    | _ => .invalid

theorem wasi_aliases_have_canonical_result :
    (["wasm32-wasi", "wasm-wasi", "wasm32-unknown-wasi",
      "wasm32-wasip1", "wasm32-unknown-wasip1"].all
      fun value => parse value.toUTF8 == .wasi) = true := by decide +kernel

theorem js_aliases_have_canonical_result :
    (["wasm-js", "wasm32-js", "wasm32-unknown-js", "wasm32-web"].all
      fun value => parse value.toUTF8 == .js) = true := by decide +kernel

theorem short_target_is_invalid : (parse "x86_64-linux".toUTF8 == .invalid) = true := by
  decide +kernel

theorem empty_fields_and_extra_parts :
    (parse "-vendor---ignored".toUTF8 == .components 0 7 8 9) = true := by decide +kernel

theorem missing_version_ends_at_input_size :
    (parse "x86_64-unknown-linux".toUTF8 == .components 6 14 20 20) = true := by decide +kernel

theorem alias_with_suffix_is_split_as_components :
    (parse "wasm32-unknown-wasip1-v1".toUTF8 == .components 6 14 21 24) = true := by decide +kernel

end ParserProofs.CLITargetTriple

end

section

/- Original module: BatchManifest. -/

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

end
