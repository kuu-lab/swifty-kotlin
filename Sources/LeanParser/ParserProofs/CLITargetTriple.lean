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
