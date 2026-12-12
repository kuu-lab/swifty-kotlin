namespace ParserProofs.CollectionCallPropagation

inductive Operation where
  | groupBy
  | associateBy
  | associateWith
  | associate
  | associateByTo
  | associateWithTo
  | groupByTo
  | map
  | filter
  | mapValues
  | mapKeys
  | filterKeys
  | filterValues
  | toList
  | take
  | drop
  | reversed
  | asReversed
  | sorted
  | distinct
  | shuffled
  | scan
  | runningFold
  | mapIndexed
  | mapNotNull
  | filterIndexed
  | filterNot
  | chunked
  | windowed
  | unknown

def Operation.ofCode : UInt8 → Operation
  | 1 => .groupBy
  | 2 => .associateBy
  | 3 => .associateWith
  | 4 => .associate
  | 5 => .associateByTo
  | 6 => .associateWithTo
  | 7 => .groupByTo
  | 8 => .map
  | 9 => .filter
  | 10 => .mapValues
  | 11 => .mapKeys
  | 12 => .filterKeys
  | 13 => .filterValues
  | 14 => .toList
  | 15 => .take
  | 16 => .drop
  | 17 => .reversed
  | 18 => .asReversed
  | 19 => .sorted
  | 20 => .distinct
  | 21 => .shuffled
  | 22 => .scan
  | 23 => .runningFold
  | 24 => .mapIndexed
  | 25 => .mapNotNull
  | 26 => .filterIndexed
  | 27 => .filterNot
  | 28 => .chunked
  | 29 => .windowed
  | _ => .unknown

structure Result where
  addList : Bool := false
  addMap : Bool := false
  deriving DecidableEq

def listOrMapResult (operation : Operation) (listReceiver mapReceiver : Bool) : Result :=
  match operation with
  | .groupBy | .associateBy | .associateWith | .associate | .associateByTo
  | .associateWithTo | .groupByTo => { addMap := listReceiver }
  | .map | .toList => { addList := mapReceiver }
  | .filter | .mapValues | .mapKeys | .filterKeys | .filterValues => { addMap := mapReceiver }
  | .take | .drop | .reversed | .asReversed | .sorted | .distinct | .shuffled
  | .scan | .runningFold => { addList := listReceiver }
  | _ => {}

def rangeAddsList : Operation → Bool
  | .toList | .map | .mapIndexed | .mapNotNull | .filter | .filterIndexed
  | .filterNot | .chunked | .windowed | .take | .drop | .sorted => true
  | _ => false

def propagate (operation : Operation) (listReceiver mapReceiver rangeReceiver : Bool) : Result :=
  let result := listOrMapResult operation listReceiver mapReceiver
  { result with addList := result.addList || (rangeReceiver && rangeAddsList operation) }

theorem noReceiverFacts (operation : Operation) :
    propagate operation false false false = {} := by
  cases operation <;> rfl

theorem unknownOperation (listReceiver mapReceiver rangeReceiver : Bool) :
    propagate .unknown listReceiver mapReceiver rangeReceiver = {} := by
  cases rangeReceiver <;> rfl

theorem rangeDoesNotAffectMap (operation : Operation) (listReceiver mapReceiver rangeReceiver : Bool) :
    (propagate operation listReceiver mapReceiver rangeReceiver).addMap =
      (listOrMapResult operation listReceiver mapReceiver).addMap := rfl

theorem filterKeepsMapAndAddsListFromRange (listReceiver : Bool) :
    propagate .filter listReceiver true true = { addList := true, addMap := true } := rfl

end ParserProofs.CollectionCallPropagation
