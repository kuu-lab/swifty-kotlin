set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.TypeAliasCycles

abbrev Graph := Array (List Nat)

def targets (graph : Graph) (node : Nat) : List Nat :=
  graph[node]?.getD []

def edge (graph : Graph) (next node : Nat) : Prop :=
  next < graph.size ∧ next ∈ targets graph node

private def mark (nodes : List Nat) (mask : Array Bool) : Array Bool :=
  match nodes with
  | [] => mask
  | node :: rest => mark rest (mask.setIfInBounds node true)

private theorem mark_lookup (nodes : List Nat) (mask : Array Bool) (node : Nat) :
    (mark nodes mask)[node]? = some true ↔
      (node < mask.size ∧ node ∈ nodes) ∨ mask[node]? = some true := by
  induction nodes generalizing mask with
  | nil => simp [mark]
  | cons head rest ih =>
    rw [mark, ih, Array.size_setIfInBounds, Array.getElem?_setIfInBounds]
    by_cases h : head = node
    · subst head
      by_cases hb : node < mask.size
      · simp [hb]
      · have hm : mask[node]? = none := getElem?_neg _ _ hb
        simp [hb]
    · simp [h, Ne.symm h]

def peel (graph : Graph) (nodes : List Nat) : List Nat :=
  let mask := mark nodes (Array.replicate graph.size false)
  nodes.filter fun node => (targets graph node).any fun next => mask[next]? == some true

theorem mem_peel {graph : Graph} {nodes : List Nat} {node : Nat} :
    node ∈ peel graph nodes ↔ node ∈ nodes ∧ ∃ next, edge graph next node ∧ next ∈ nodes := by
  simp [peel, edge, List.any_eq_true, mark_lookup, Array.getElem?_replicate, and_assoc]
  intro _
  constructor
  · rintro ⟨next, htarget, hbound, hnext⟩
    exact ⟨next, hbound, htarget, hnext⟩
  · rintro ⟨next, hbound, htarget, hnext⟩
    exact ⟨next, htarget, hbound, hnext⟩

def closed (graph : Graph) (keep : Nat → Prop) : Prop :=
  ∀ node, keep node → ∃ next, edge graph next node ∧ keep next

private theorem closed_not_accessible {graph : Graph} {keep : Nat → Prop}
    (hClosed : closed graph keep) (node : Nat) (kept : keep node) : ¬ Acc (edge graph) node := by
  intro accessible
  induction accessible with
  | intro current _ ih =>
    obtain ⟨next, hEdge, hNext⟩ := hClosed current kept
    exact ih next hEdge hNext

private def settle (graph : Graph) : Nat → List Nat → List Nat
  | 0, nodes => nodes
  | fuel + 1, nodes =>
    let remaining := peel graph nodes
    if remaining.length = nodes.length then nodes else settle graph fuel remaining

private theorem peel_length (graph : Graph) (nodes : List Nat) :
    (peel graph nodes).length ≤ nodes.length :=
  List.length_filter_le _ _

private theorem settle_closed (graph : Graph) (fuel : Nat) (nodes : List Nat)
    (bound : nodes.length ≤ fuel) : closed graph (· ∈ settle graph fuel nodes) := by
  induction fuel generalizing nodes with
  | zero =>
    have nilNodes : nodes = [] := List.length_eq_zero_iff.mp (Nat.eq_zero_of_le_zero bound)
    simp [nilNodes, closed, settle]
  | succ fuel ih =>
    rw [settle]
    split
    · rename_i sameLength
      have unchanged : peel graph nodes = nodes := List.filter_sublist.eq_of_length sameLength
      intro node present
      have peeled : node ∈ peel graph nodes := by rwa [unchanged]
      exact (mem_peel.mp peeled).2
    · rename_i changedLength
      exact ih _ (by have := peel_length graph nodes; omega)

private theorem settle_retains_closed (graph : Graph) (keep : Nat → Prop)
    (hclosed : closed graph keep) (fuel : Nat) (nodes : List Nat)
    (contains : ∀ node, keep node → node ∈ nodes) :
    ∀ node, keep node → node ∈ settle graph fuel nodes := by
  induction fuel generalizing nodes with
  | zero => exact contains
  | succ fuel ih =>
    rw [settle]
    split
    · exact contains
    · apply ih
      intro node kept
      obtain ⟨next, hEdge, hKeep⟩ := hclosed node kept
      exact mem_peel.mpr ⟨contains node kept, next, hEdge, contains next hKeep⟩

private def detectByPeeling (graph : Graph) : List Nat :=
  settle graph graph.size (List.range graph.size)

private theorem peeling_closed (graph : Graph) : closed graph (· ∈ detectByPeeling graph) := by
  exact settle_closed graph _ _ (by simp)

private theorem peeling_iff_not_accessible (graph : Graph) (node : Nat) (valid : node < graph.size) :
    node ∈ detectByPeeling graph ↔ ¬ Acc (edge graph) node := by
  constructor
  · exact closed_not_accessible (peeling_closed graph) node
  · intro inaccessible
    classical
    apply settle_retains_closed graph (fun n => n < graph.size ∧ ¬ Acc (edge graph) n)
    · intro current hCurrent
      apply Classical.byContradiction
      intro noNext
      apply hCurrent.2
      constructor
      intro next hEdge
      apply Classical.byContradiction
      intro hNext
      exact noNext ⟨next, hEdge, hEdge.1, hNext⟩
    · intro n hn
      exact List.mem_range.mpr hn.1
    · exact ⟨valid, inaccessible⟩

-- Zero marks a survivor. Positive ranks record the order in which sinks were removed.
private def candidateRanks (graph : Graph) : Array Nat := Id.run do
  let size := graph.size
  let mut predecessors := Array.replicate size ([] : List Nat)
  let mut degrees := Array.replicate size 0
  let mut queue := #[]
  for node in [:size] do
    let mut degree := 0
    for target in targets graph node do
      if target < size then
        predecessors := predecessors.modify target (node :: ·)
        degree := degree + 1
    degrees := degrees.setIfInBounds node degree
    if degree == 0 then queue := queue.push node
  let mut ranks := Array.replicate size 0
  for index in [:size] do
    if let some node := queue[index]? then
      ranks := ranks.setIfInBounds node (index + 1)
      for predecessor in predecessors[node]?.getD [] do
        let remaining := (degrees[predecessor]?.getD 0) - 1
        degrees := degrees.setIfInBounds predecessor remaining
        if remaining == 0 then queue := queue.push predecessor
    else
      break
  return ranks

private def rankAt (ranks : Array Nat) (node : Nat) : Nat :=
  ranks[node]?.getD 0

private def validRank (graph : Graph) (ranks : Array Nat) (node : Nat) : Bool :=
  let rank := rankAt ranks node
  if rank == 0 then
    (targets graph node).any fun target => target < graph.size && rankAt ranks target == 0
  else
    (targets graph node).all fun target =>
      target >= graph.size || (0 < rankAt ranks target && rankAt ranks target < rank)

private def validRanks (graph : Graph) (ranks : Array Nat) : Bool :=
  (List.range graph.size).all (validRank graph ranks)

private theorem validRank_at {graph : Graph} {ranks : Array Nat} {node : Nat}
    (checked : validRanks graph ranks = true) (valid : node < graph.size) :
    validRank graph ranks node = true :=
  List.all_eq_true.mp checked node (List.mem_range.mpr valid)

private theorem zeroRanks_closed {graph : Graph} {ranks : Array Nat}
    (checked : validRanks graph ranks = true) :
    closed graph (fun node => node < graph.size ∧ rankAt ranks node = 0) := by
  intro node ⟨valid, hRank⟩
  have h := validRank_at checked valid
  simp [validRank, hRank, List.any_eq_true] at h
  obtain ⟨next, hTarget, hBound, hZero⟩ := h
  exact ⟨next, ⟨hBound, hTarget⟩, hBound, hZero⟩

private theorem positiveRank_accessible {graph : Graph} {ranks : Array Nat}
    (checked : validRanks graph ranks = true) (node : Nat)
    (valid : node < graph.size) (positive : 0 < rankAt ranks node) :
    Acc (edge graph) node := by
  induction node using (measure (rankAt ranks)).wf.induction with
  | h node ih =>
    constructor
    intro next hEdge
    have h := validRank_at checked valid
    simp [validRank, Nat.ne_of_gt positive, List.all_eq_true] at h
    have hNext := h next hEdge.2
    simp [Nat.not_le_of_gt hEdge.1] at hNext
    exact ih next hNext.2 hEdge.1 hNext.1

private theorem verifiedRanks_iff_not_accessible {graph : Graph} {ranks : Array Nat}
    (checked : validRanks graph ranks = true) (node : Nat) (valid : node < graph.size) :
    rankAt ranks node = 0 ↔ ¬ Acc (edge graph) node := by
  constructor
  · intro hRank
    exact closed_not_accessible (zeroRanks_closed checked) node ⟨valid, hRank⟩
  · intro inaccessible
    by_cases hRank : rankAt ranks node = 0
    · exact hRank
    · exact False.elim (inaccessible (positiveRank_accessible checked node valid (Nat.pos_of_ne_zero hRank)))

def detectWithWorklist (graph : Graph) : Option (List Nat) :=
  let ranks := candidateRanks graph
  if validRanks graph ranks then
    some ((List.range graph.size).filter fun node => rankAt ranks node == 0)
  else
    none

def detect (graph : Graph) : List Nat :=
  match detectWithWorklist graph with
  | some cyclic => cyclic
  | none => detectByPeeling graph

theorem detect_iff_not_accessible (graph : Graph) (node : Nat) (valid : node < graph.size) :
    node ∈ detect graph ↔ ¬ Acc (edge graph) node := by
  by_cases checked : validRanks graph (candidateRanks graph) = true
  · simp only [detect, detectWithWorklist, checked, ite_true]
    simpa [List.mem_range, valid] using verifiedRanks_iff_not_accessible checked node valid
  · simpa only [detect, detectWithWorklist, checked, Bool.false_eq_true, ite_false] using
      peeling_iff_not_accessible graph node valid

end ParserProofs.TypeAliasCycles
end

section
namespace ParserProofs.TypeAliasExpansion

inductive EntryDecision where
  | substitute | cycle | depthLimit
  deriving DecidableEq

def enter (symbol : UInt64) (visited : Array UInt64) (depth limit : Nat) : EntryDecision :=
  if visited.contains symbol then .cycle
  else if depth >= limit then .depthLimit
  else .substitute

inductive ActualKind where
  | absent | classType | alias
  deriving DecidableEq

inductive TargetDecision where
  | keep
  | followAlias (makeNullable : Bool)
  | useActualClass
  | followActualAlias (makeNullable : Bool)
  deriving DecidableEq

def target (isAlias isExpect : Bool) (actual : ActualKind) (nullable : Bool) : TargetDecision :=
  if isAlias then .followAlias nullable
  else if isExpect then
    match actual with
    | .classType => .useActualClass
    | .alias => .followActualAlias nullable
    | .absent => .keep
  else .keep

theorem cycle_takes_priority (symbol : UInt64) (visited : Array UInt64) (depth limit : Nat)
    (seen : visited.contains symbol = true) : enter symbol visited depth limit = .cycle := by
  rw [enter, seen]
  rfl

theorem depth_stops_expansion (symbol : UInt64) (visited : Array UInt64) (depth limit : Nat)
    (unseen : visited.contains symbol = false) (exhausted : limit ≤ depth) :
    enter symbol visited depth limit = .depthLimit := by
  rw [enter, unseen]
  simp [exhausted]

theorem within_limit (symbol : UInt64) (visited : Array UInt64) (depth limit : Nat)
    (unseen : visited.contains symbol = false) (allowed : depth < limit) :
    enter symbol visited depth limit = .substitute := by
  rw [enter, unseen]
  simp [Nat.not_le.mpr allowed]

theorem direct_alias_takes_priority (isExpect : Bool) (actual : ActualKind) (nullable : Bool) :
    target true isExpect actual nullable = .followAlias nullable := rfl

theorem actual_alias_preserves_nullable_marker (nullable : Bool) :
    target false true .alias nullable = .followActualAlias nullable := rfl

theorem absent_actual_keeps_type (nullable : Bool) :
    target false true .absent nullable = .keep := rfl

end ParserProofs.TypeAliasExpansion
end

section
namespace TypeArguments

inductive Token where
  | openAngle
  | closeAngle
  | boundary
  | other
  | eof

inductive Stop where
  | missingOpen
  | closed
  | recovery
  | eof

structure Result where
  stop : Stop
  remaining : List Token

def scan (nested : Nat) (tokens : List Token) : Result :=
  match tokens with
  | [] => ⟨.eof, []⟩
  | token :: rest =>
    match token, nested with
    | .eof, _ => ⟨.eof, tokens⟩
    | .boundary, 0 => ⟨.recovery, tokens⟩
    | .closeAngle, 0 => ⟨.closed, rest⟩
    | .openAngle, n => scan (n + 1) rest
    | .closeAngle, n + 1 => scan n rest
    | _, n => scan n rest
termination_by tokens.length

def parse (tokens : List Token) : Result :=
  match tokens with
  | .openAngle :: rest => scan 0 rest
  | _ => ⟨.missingOpen, tokens⟩

inductive ReachesBoundary : Nat → List Token → List Token → Prop where
  | here (suffix : List Token) : ReachesBoundary 0 (.boundary :: suffix) suffix
  | openAngle : ReachesBoundary (n + 1) rest suffix →
      ReachesBoundary n (.openAngle :: rest) suffix
  | closeAngle : ReachesBoundary n rest suffix →
      ReachesBoundary (n + 1) (.closeAngle :: rest) suffix
  | nestedBoundary : ReachesBoundary (n + 1) rest suffix →
      ReachesBoundary (n + 1) (.boundary :: rest) suffix
  | other : ReachesBoundary n rest suffix →
      ReachesBoundary n (.other :: rest) suffix

theorem scanPreservesBoundary (path : ReachesBoundary nested tokens suffix) :
    scan nested tokens = ⟨.recovery, .boundary :: suffix⟩ := by
  induction path with
  | here => simp [scan]
  | openAngle _ ih => simpa [scan] using ih
  | closeAngle _ ih => simpa [scan] using ih
  | nestedBoundary _ ih => simpa [scan] using ih
  | other _ ih => simpa [scan] using ih

theorem parsePreservesBoundary (path : ReachesBoundary 0 tokens suffix) :
    parse (.openAngle :: tokens) = ⟨.recovery, .boundary :: suffix⟩ :=
  scanPreservesBoundary path

theorem scanRecoveryBoundary (stopped : (scan nested tokens).stop = .recovery) :
    ∃ suffix, (scan nested tokens).remaining = .boundary :: suffix ∧
      ReachesBoundary nested tokens suffix := by
  induction nested, tokens using scan.induct with
  | case1 => simp [scan] at stopped
  | case2 => simp [scan] at stopped
  | case3 rest => exact ⟨rest, by simp [scan], .here rest⟩
  | case4 => simp [scan] at stopped
  | case5 rest n ih =>
    simp only [scan] at stopped ⊢
    obtain ⟨suffix, remaining, path⟩ := ih stopped
    exact ⟨suffix, remaining, .openAngle path⟩
  | case6 rest n ih =>
    simp only [scan] at stopped ⊢
    obtain ⟨suffix, remaining, path⟩ := ih stopped
    exact ⟨suffix, remaining, .closeAngle path⟩
  | case7 token rest n _ _ _ _ _ ih =>
    cases token <;> cases n <;> simp_all [scan]
    all_goals
      obtain ⟨suffix, remaining, path⟩ := ih
      exact ⟨suffix, remaining, by first | exact .nestedBoundary path | exact .other path⟩

theorem scanReachesBoundary
    (result : scan nested tokens = ⟨.recovery, .boundary :: suffix⟩) :
    ReachesBoundary nested tokens suffix := by
  obtain ⟨found, remaining, path⟩ := scanRecoveryBoundary (congrArg Result.stop result)
  have sameSuffix := List.cons.inj ((congrArg Result.remaining result).symm.trans remaining)
  rw [sameSuffix.2]
  exact path

theorem parseRecoveryBoundary (stopped : (parse tokens).stop = .recovery) :
    ∃ suffix, (parse tokens).remaining = .boundary :: suffix := by
  cases tokens with
  | nil => simp [parse] at stopped
  | cons token rest =>
    cases token <;> simp [parse] at stopped ⊢
    obtain ⟨suffix, remaining, _⟩ := scanRecoveryBoundary stopped
    exact ⟨suffix, remaining⟩

theorem parseRecoveryIff :
    parse (.openAngle :: tokens) = ⟨.recovery, .boundary :: suffix⟩ ↔
      ReachesBoundary 0 tokens suffix :=
  ⟨scanReachesBoundary, parsePreservesBoundary⟩

theorem scanRemainingIsSuffix (nested : Nat) (tokens : List Token) :
    (scan nested tokens).remaining <:+ tokens := by
  induction nested, tokens using scan.induct with
  | case1 => simp [scan]
  | case2 => simp [scan]
  | case3 => simp [scan]
  | case4 => simp [scan]
  | case5 rest n ih => simpa only [scan] using ih.trans (List.suffix_cons .openAngle rest)
  | case6 rest n ih => simpa only [scan] using ih.trans (List.suffix_cons .closeAngle rest)
  | case7 token rest n _ _ _ _ _ ih =>
    have suffix := ih.trans (List.suffix_cons token rest)
    cases token <;> cases n <;> simp_all [scan]

theorem parseRemainingIsSuffix (tokens : List Token) :
    (parse tokens).remaining <:+ tokens := by
  cases tokens with
  | nil => simp [parse]
  | cons token rest =>
    cases token <;> simp [parse]
    exact (scanRemainingIsSuffix 0 rest).trans (List.suffix_cons .openAngle rest)

inductive ScansPrefix : Nat → List Token → Nat → Prop where
  | empty : ScansPrefix n [] n
  | openAngle : ScansPrefix (n + 1) rest final → ScansPrefix n (.openAngle :: rest) final
  | closeAngle : ScansPrefix n rest final → ScansPrefix (n + 1) (.closeAngle :: rest) final
  | nestedBoundary : ScansPrefix (n + 1) rest final →
      ScansPrefix (n + 1) (.boundary :: rest) final
  | other : ScansPrefix n rest final → ScansPrefix n (.other :: rest) final

theorem scanAfterPrefix (path : ScansPrefix nested consumed final) (tail : List Token) :
    scan nested (consumed ++ tail) = scan final tail := by
  induction path with
  | empty => rfl
  | openAngle _ ih => simpa [scan] using ih
  | closeAngle _ ih => simpa [scan] using ih
  | nestedBoundary _ ih => simpa [scan] using ih
  | other _ ih => simpa [scan] using ih

theorem scanClosedPrefix (result : scan nested tokens = ⟨.closed, suffix⟩) :
    ∃ consumed, tokens = consumed ++ (.closeAngle :: suffix) ∧ ScansPrefix nested consumed 0 := by
  induction nested, tokens using scan.induct with
  | case1 => simp [scan] at result
  | case2 => simp [scan] at result
  | case3 => simp [scan] at result
  | case4 rest =>
    have remaining : rest = suffix := by simpa [scan] using result
    exact ⟨[], by simp [remaining], .empty⟩
  | case5 rest n ih =>
    obtain ⟨consumed, split, path⟩ := ih (by simpa only [scan] using result)
    exact ⟨.openAngle :: consumed, by simp [split], .openAngle path⟩
  | case6 rest n ih =>
    obtain ⟨consumed, split, path⟩ := ih (by simpa only [scan] using result)
    exact ⟨.closeAngle :: consumed, by simp [split], .closeAngle path⟩
  | case7 token rest n _ _ _ _ _ ih =>
    cases token <;> cases n <;> simp_all [scan]
    case boundary.succ =>
      obtain ⟨consumed, split, path⟩ := ih
      exact ⟨.boundary :: consumed, by simp [split], .nestedBoundary path⟩
    all_goals
      obtain ⟨consumed, split, path⟩ := ih
      exact ⟨.other :: consumed, by simp [split], .other path⟩

theorem parseClosedIff :
    parse (.openAngle :: tokens) = ⟨.closed, suffix⟩ ↔
      ∃ consumed, tokens = consumed ++ (.closeAngle :: suffix) ∧ ScansPrefix 0 consumed 0 := by
  constructor
  · exact scanClosedPrefix
  · rintro ⟨consumed, rfl, path⟩
    change scan 0 (consumed ++ (.closeAngle :: suffix)) = ⟨.closed, suffix⟩
    rw [scanAfterPrefix path]
    simp [scan]

theorem scanPreservesEOF (nested : Nat) (beforeEOF suffix : List Token) :
    (.eof :: suffix) <:+ (scan nested (beforeEOF ++ (.eof :: suffix))).remaining := by
  induction beforeEOF generalizing nested with
  | nil => simp [scan]
  | cons token beforeEOF ih =>
    have inputSuffix := List.suffix_append beforeEOF (.eof :: suffix)
    have inputConsSuffix := inputSuffix.trans (List.suffix_cons token (beforeEOF ++ (.eof :: suffix)))
    cases token <;> cases nested <;> simp_all [scan]

theorem parsePreservesEOF (beforeEOF suffix : List Token) :
    (.eof :: suffix) <:+ (parse (beforeEOF ++ (.eof :: suffix))).remaining := by
  cases beforeEOF with
  | nil => simp [parse]
  | cons token beforeEOF =>
    have inputSuffix := List.suffix_append beforeEOF (.eof :: suffix)
    have inputConsSuffix := inputSuffix.trans (List.suffix_cons token (beforeEOF ++ (.eof :: suffix)))
    cases token <;> simp_all [parse]
    exact scanPreservesEOF 0 beforeEOF suffix

end TypeArguments
end

section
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
end

section

set_option warningAsError true

namespace ParserProofs.TypeArgumentConsumption

def projectionNext (token : TypeArguments.Token) (depth : Nat) : Option Nat :=
  match token with
  | .eof => none
  | .boundary => if depth = 0 then none else some depth
  | .closeAngle => if depth = 0 then none else some (depth - 1)
  | .openAngle => some (depth + 1)
  | .other => some depth

def truncateAtProjectionStop (depth : Nat) : List TypeArguments.Token → List TypeArguments.Token
  | [] => []
  | token :: rest =>
    match projectionNext token depth with
    | none => [token]
    | some next => token :: truncateAtProjectionStop next rest

theorem projectionStopMatchesScan (stopped : projectionNext token depth = none) :
    TypeArguments.scan depth (token :: rest) =
      ⟨(TypeArguments.scan depth [token]).stop, (TypeArguments.scan depth [token]).remaining ++ rest⟩ := by
  cases depth <;> cases token <;> simp_all [projectionNext, TypeArguments.scan]

theorem projectionAdvanceMatchesScan (advanced : projectionNext token depth = some next) :
    TypeArguments.scan depth (token :: rest) = TypeArguments.scan next rest := by
  cases depth <;> cases token <;> simp_all [projectionNext, TypeArguments.scan]
  case succ.boundary =>
    rw [← advanced]
    simp [TypeArguments.scan]

theorem truncationPreservesScan (depth : Nat) (tokens : List TypeArguments.Token) :
    let truncated := truncateAtProjectionStop depth tokens
    ∃ unread, tokens = truncated ++ unread ∧
      TypeArguments.scan depth tokens =
        ⟨(TypeArguments.scan depth truncated).stop, (TypeArguments.scan depth truncated).remaining ++ unread⟩ := by
  induction tokens generalizing depth with
  | nil => exact ⟨[], by simp [truncateAtProjectionStop], by simp [truncateAtProjectionStop, TypeArguments.scan]⟩
  | cons token rest ih =>
    cases step : projectionNext token depth with
    | none =>
      exact ⟨rest, by simp [truncateAtProjectionStop, step],
        by simpa [truncateAtProjectionStop, step] using projectionStopMatchesScan (rest := rest) step⟩
    | some next =>
      obtain ⟨unread, suffix, result⟩ := ih next
      refine ⟨unread, ?_, ?_⟩
      · simpa [truncateAtProjectionStop, step] using congrArg (List.cons token) suffix
      · simp only [truncateAtProjectionStop, step, projectionAdvanceMatchesScan step]
        exact result

end ParserProofs.TypeArgumentConsumption

end
