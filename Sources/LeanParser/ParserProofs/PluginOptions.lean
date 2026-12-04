set_option warningAsError true

namespace ParserProofs.PluginOptions

def pluginPrefix : List UInt8 := [0x70, 0x6c, 0x75, 0x67, 0x69, 0x6e, 0x3a]
def colonByte : UInt8 := 0x3a
def equalsByte : UInt8 := 0x3d

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def readU64 (bytes : List UInt8) (pos : Nat) : Nat :=
  (List.range 8).foldl (fun acc index =>
    acc + (bytes.getD (pos + index) 0).toNat * 256 ^ index) 0

def writeU64 (value : Nat) : List UInt8 :=
  (List.range 8).map fun index => UInt8.ofNat ((value / 256 ^ index) % 256)

def slice (bytes : List UInt8) (start count : Nat) : List UInt8 :=
  (bytes.drop start).take count

def appendU64 (bytes : List UInt8) (value : Nat) : List UInt8 :=
  bytes ++ writeU64 value

def appendFrame (bytes payload : List UInt8) : List UInt8 :=
  appendU64 bytes payload.length ++ payload

/-- Internal binary input: a count, followed by length-prefixed UTF-8 flag
    byte strings. Length prefixes make separators inside values unambiguous. -/
def parseInputLoop (bytes : List UInt8) (pos remaining : Nat) (acc : List (List UInt8)) : Nat → Option (List (List UInt8))
  | 0 => none
  | fuel + 1 =>
    if remaining == 0 then
      if pos == bytes.length then some acc else none
    else if pos + 8 > bytes.length then
      none
    else
      let length := readU64 bytes pos
      let start := pos + 8
      if start + length > bytes.length then
        none
      else
        parseInputLoop bytes (start + length) (remaining - 1) (acc ++ [slice bytes start length]) fuel

def parseInput (bytes : List UInt8) : Option (List (List UInt8)) :=
  if bytes.length < 8 then
    none
  else
    let count := readU64 bytes 0
    parseInputLoop bytes 8 count [] (count + 1)

def encodeInput (flags : List (List UInt8)) : List UInt8 :=
  flags.foldl (fun acc flag => appendFrame acc flag) (writeU64 flags.length)

def findByteLoop (bytes : List UInt8) (pos finish : Nat) (needle : UInt8) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if pos < finish then
      if bytes.getD pos 0 == needle then
        some pos
      else
        findByteLoop bytes (pos + 1) finish needle fuel
    else
      none

def findByte (bytes : List UInt8) (start : Nat) (needle : UInt8) : Option Nat :=
  findByteLoop bytes start bytes.length needle (bytes.length + 1)

structure PluginOption where
  pluginID : List UInt8
  key : List UInt8
  value : List UInt8
  deriving Repr, BEq

/-- Parse exactly the legacy shape `plugin:<id>:<key>=<value>`. Only the
    first colon and first equals sign are delimiters; later ones remain part
    of the key or value. Empty keys, values, and IDs retain legacy behavior. -/
def parseFlag (bytes : List UInt8) : Option PluginOption :=
  if bytes.take pluginPrefix.length != pluginPrefix then
    none
  else
    match findByte bytes pluginPrefix.length colonByte with
    | none => none
    | some colon =>
      match findByte bytes (colon + 1) equalsByte with
      | none => none
      | some equals =>
        some {
          pluginID := slice bytes pluginPrefix.length (colon - pluginPrefix.length)
          key := slice bytes (colon + 1) (equals - colon - 1)
          value := slice bytes (equals + 1) (bytes.length - equals - 1)
        }

def collectValid : List (List UInt8) → List PluginOption → List PluginOption
  | [], acc => acc
  | flag :: rest, acc =>
    match parseFlag flag with
    | some option => collectValid rest (acc ++ [option])
    | none => collectValid rest acc

def serializeOption (option : PluginOption) : List UInt8 :=
  appendFrame (appendFrame (appendFrame [] option.pluginID) option.key) option.value

def serializeOptions (options : List PluginOption) : List UInt8 :=
  options.foldl (fun acc option => acc ++ serializeOption option) (writeU64 options.length)

def plan (bytes : List UInt8) : List UInt8 :=
  match parseInput bytes with
  | some flags => serializeOptions (collectValid flags [])
  | none => []

def valuesFor (bytes : List UInt8) (pluginID key : List UInt8) : Option (List (List UInt8)) :=
  match parseInput bytes with
  | none => none
  | some flags =>
    some ((collectValid flags []).filterMap fun option =>
      if option.pluginID == pluginID && option.key == key then some option.value else none)

def repeatedFixture : List UInt8 :=
  encodeInput [
    asciiBytes "plugin:example:annotation=first",
    asciiBytes "not-a-plugin",
    asciiBytes "plugin:other:annotation=ignored",
    asciiBytes "plugin:example:annotation=second=with=equals:and:colon",
    asciiBytes "plugin:example:annotation="
  ]

theorem repeated_values_preserve_input_order_instance :
    valuesFor repeatedFixture (asciiBytes "example") (asciiBytes "annotation") =
      some [asciiBytes "first", asciiBytes "second=with=equals:and:colon", asciiBytes ""] := by
  native_decide

theorem empty_key_and_id_are_preserved_instance :
    valuesFor (encodeInput [asciiBytes "plugin::=empty=key"])
      (asciiBytes "") (asciiBytes "") = some [asciiBytes "empty=key"] := by
  native_decide

theorem incomplete_flags_do_not_contribute_instance :
    valuesFor (encodeInput [
      asciiBytes "plugin:example-no-option-separator",
      asciiBytes "plugin:example:key-without-equals",
      asciiBytes "plugin:example:key=value"
    ]) (asciiBytes "example") (asciiBytes "key") = some [asciiBytes "value"] := by
  native_decide

theorem malformed_input_is_rejected_instance :
    plan [1, 2, 3] = [] := by native_decide

end ParserProofs.PluginOptions
