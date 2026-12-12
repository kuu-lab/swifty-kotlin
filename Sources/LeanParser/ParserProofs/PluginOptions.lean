import ParserProofs.IncrementalCache

set_option warningAsError true

namespace ParserProofs.PluginOptions

open ParserProofs.CLIArguments

def pluginPrefix : List UInt8 := [0x70, 0x6c, 0x75, 0x67, 0x69, 0x6e, 0x3a]
def colonByte : UInt8 := 0x3a
def equalsByte : UInt8 := 0x3d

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
  | [], acc => acc.reverse
  | flag :: rest, acc =>
    match parseFlag flag with
    | some option => collectValid rest (option :: acc)
    | none => collectValid rest acc

def serializeOption (option : PluginOption) : List UInt8 :=
  appendFrame (appendFrame (appendFrame [] option.pluginID) option.key) option.value

def serializeOptions (options : List PluginOption) : List UInt8 := Id.run do
  let mut words := (writeU64 options.length).toArray
  for option in options do
    for byte in serializeOption option do
      words := words.push byte
  return words.toList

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
  ParserProofs.CLIArguments.encodeInput [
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
    valuesFor (ParserProofs.CLIArguments.encodeInput [asciiBytes "plugin::=empty=key"])
      (asciiBytes "") (asciiBytes "") = some [asciiBytes "empty=key"] := by
  native_decide

theorem incomplete_flags_do_not_contribute_instance :
    valuesFor (ParserProofs.CLIArguments.encodeInput [
      asciiBytes "plugin:example-no-option-separator",
      asciiBytes "plugin:example:key-without-equals",
      asciiBytes "plugin:example:key=value"
    ]) (asciiBytes "example") (asciiBytes "key") = some [asciiBytes "value"] := by
  native_decide

theorem malformed_input_is_rejected_instance :
    plan [1, 2, 3] = [] := by native_decide

end ParserProofs.PluginOptions
