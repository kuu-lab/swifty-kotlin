namespace ParserProofs.TypeDisplay

inductive Style where
  | diagnostic
  | reflection
  deriving DecidableEq

inductive Nullability where
  | nonNull
  | nullable
  | platform
  deriving DecidableEq

inductive Form where
  | error
  | unit
  | builtin
  | name
  | nominal
  | function
  | intersection
  | kClass
  | covariant
  | contravariant
  | star

def suffix (style : Style) (nullability : Nullability) : String :=
  match style, nullability with
  | _, .nullable => "?"
  | .diagnostic, .platform => "!"
  | _, _ => ""

def qualify (style : Style) (qualifier name : String) : String :=
  if style == .reflection then qualifier ++ name else name

def typeArguments (arguments : Array String) : String :=
  if arguments.isEmpty then "" else "<" ++ String.intercalate ", " arguments.toList ++ ">"

def functionName (style : Style) (nullability : Nullability) (contexts : Array String)
    (isSuspend : Bool) (receiver : Option String) (parameters : Array String)
    (result : String) : String :=
  let context := if contexts.isEmpty then "" else "context(" ++ String.intercalate ", " contexts.toList ++ ") "
  let suspend := if isSuspend then "suspend " else ""
  let receiver := receiver.map (· ++ ".") |>.getD ""
  let base := context ++ suspend ++ receiver ++ "(" ++ String.intercalate ", " parameters.toList ++ ") -> " ++ result
  if style == .reflection && nullability == .nullable then "(" ++ base ++ ")?"
  else base ++ suffix style nullability

def format (form : Form) (style : Style) (nullability : Nullability) (name : String)
    (children : Array String) (contextCount : Nat) (hasReceiver isSuspend : Bool) : Option String := do
  let ending := suffix style nullability
  match form with
  | .error => return "<error>"
  | .unit => return qualify style "kotlin." "Unit" ++ suffix .diagnostic nullability
  | .builtin => return qualify style "kotlin." name ++ ending
  | .name => return name ++ ending
  | .nominal =>
    let base ← children[0]?
    return base ++ typeArguments (children.extract 1) ++ ending
  | .function =>
    let parameterStart := contextCount + (if hasReceiver then 1 else 0)
    if parameterStart >= children.size then none else
      let result ← children.back?
      let receiver := if hasReceiver then children[contextCount]? else none
      return functionName style nullability (children.extract 0 contextCount) isSuspend receiver
        (children.extract parameterStart (children.size - 1)) result
  | .intersection => return String.intercalate " & " children.toList
  | .kClass => return qualify style "kotlin.reflect." "KClass" ++ typeArguments children ++ ending
  | .covariant => return "out " ++ (← children[0]?)
  | .contravariant => return "in " ++ (← children[0]?)
  | .star => return "*"

theorem platformSuffix (style : Style) :
    suffix style .platform = if style = .reflection then "" else "!" := by
  cases style <;> rfl

theorem invariantUnitPlatformSuffix (style : Style) :
    format .unit style .platform "" #[] 0 false false = some (qualify style "kotlin." "Unit" ++ "!") := by
  cases style <;> rfl

end ParserProofs.TypeDisplay
