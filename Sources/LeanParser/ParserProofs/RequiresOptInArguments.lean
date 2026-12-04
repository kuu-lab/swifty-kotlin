import Std

set_option warningAsError true

namespace ParserProofs.RequiresOptInArguments

inductive Level where
  | warning
  | error
  deriving DecidableEq

def parseLevel (value : String) : Option Level :=
  let name := (value.splitOn ".").reverse.find? (!·.isEmpty)
  if name == some "WARNING" then some .warning
  else if name == some "ERROR" then some .error
  else none

inductive Argument where
  | positional (value : String)
  | namedMessage
  | namedLevel (value : String)
  | ignored

structure Selection where
  namedMessage : Option Nat := none
  positionalMessage : Option Nat := none
  namedLevel : Option Level := none
  positionalLevel : Option Level := none

def select (arguments : List Argument) : Option Nat × Level :=
  let selected := arguments.zipIdx.foldl (init := ({} : Selection)) fun state (argument, index) =>
    match argument with
    | .positional value =>
      { state with
        positionalMessage := state.positionalMessage.orElse fun _ => some index
        positionalLevel := state.positionalLevel.orElse fun _ => parseLevel value }
    | .namedMessage => { state with namedMessage := some index }
    | .namedLevel value => { state with namedLevel := some ((parseLevel value).getD .error) }
    | .ignored => state
  (selected.namedMessage.orElse fun _ => selected.positionalMessage,
    (selected.namedLevel.orElse fun _ => selected.positionalLevel).getD .error)

example : select [.positional "message", .positional "LEVEL..WARNING.",
    .positional "ERROR"] = (some 0, .warning) := by native_decide

example : select [.positional "WARNING", .namedLevel "WARNING",
    .namedMessage, .namedLevel "INVALID", .namedMessage] =
    (some 4, .error) := by native_decide

example : select [.ignored, .positional "OTHER",
    .positional "LEVEL.ERROR.WARNING", .namedLevel "LEVEL.ERROR"] =
    (some 1, .error) := by native_decide

example : select [] = (none, .error) := by native_decide

end ParserProofs.RequiresOptInArguments
