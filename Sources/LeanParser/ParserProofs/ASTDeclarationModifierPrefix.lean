namespace ParserProofs.ASTDeclarationModifierPrefix

inductive TokenClass where
  | other
  | openAngle
  | closeAngle
  | openParen
  | closeParen
  | openBracket
  | closeBracket
  | openBrace
  | closeBrace
  | templateStart
  | templateEnd
  | dot
  | funKeyword
  | classKeyword
  | objectKeyword
  | interfaceKeyword
  | valKeyword
  | varKeyword
  | typealiasKeyword
  deriving DecidableEq, Repr

structure PrefixToken where
  kind : TokenClass := .other
  keyword : Nat := 0
  mappedModifier : Bool := false
  deriving DecidableEq, Repr

structure Depth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  deriving DecidableEq, Repr

def Depth.step (depth : Depth) : TokenClass → Depth
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | _ => depth

def Depth.isTopLevel (depth : Depth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def isDeclarationBoundary : TokenClass → Bool
  | .classKeyword | .objectKeyword | .interfaceKeyword | .valKeyword | .varKeyword | .typealiasKeyword => true
  | _ => false

def nextTopLevelKeywordIsInterface : List PrefixToken → Depth → Bool
  | [], _ => false
  | token :: rest, depth =>
    let depth := depth.step token.kind
    if depth.isTopLevel && token.keyword != 0 then
      token.kind == .interfaceKeyword
    else
      nextTopLevelKeywordIsInterface rest depth

structure ScanState where
  depth : Depth := {}
  seen : List Nat := []
  modifierIndices : List Nat := []
  repeatedIndices : List Nat := []
  targetIndex : Option Nat := none
  deriving DecidableEq, Repr

def insertFunModifier (state : ScanState) (token : PrefixToken) (index : Nat) : ScanState :=
  if state.seen.contains token.keyword then state
  else { state with
    seen := token.keyword :: state.seen,
    modifierIndices := index :: state.modifierIndices }

def insertModifier (state : ScanState) (token : PrefixToken) (index : Nat) (qualified : Bool) : ScanState :=
  if !token.mappedModifier || qualified then state
  else if state.seen.contains token.keyword then
    { state with repeatedIndices := index :: state.repeatedIndices }
  else
    { state with
      seen := token.keyword :: state.seen,
      modifierIndices := index :: state.modifierIndices }

def scanTokens (target : Nat) : List PrefixToken → ScanState → Nat → Bool → ScanState × Nat
  | [], state, index, _ => (state, index)
  | token :: rest, state, index, previousDot =>
    let depth := state.depth.step token.kind
    let atTop := depth.isTopLevel
    let state := { state with depth := depth }
    let state := if atTop && token.keyword != 0 && token.keyword == target && state.targetIndex.isNone then
        { state with targetIndex := some index }
      else state
    if atTop && token.keyword != 0 && token.kind == .funKeyword then
      if target == 0 && nextTopLevelKeywordIsInterface rest depth then
        scanTokens target rest (insertFunModifier state token index) (index + 1) false
      else
        (state, index)
    else if atTop && token.keyword != 0 && isDeclarationBoundary token.kind then
      (state, index)
    else
      let nextDot := match rest with
        | next :: _ => next.kind == .dot
        | [] => false
      let qualified := previousDot || nextDot
      scanTokens target rest (if atTop then insertModifier state token index qualified else state) (index + 1) (token.kind == .dot)

structure ScanResult where
  stopIndex : Nat
  modifierIndices : List Nat
  repeatedIndices : List Nat
  targetIndex : Option Nat
  deriving DecidableEq, Repr

def scan (tokens : List PrefixToken) (target : Nat) : ScanResult :=
  let (state, stopIndex) := scanTokens target tokens {} 0 false
  ⟨stopIndex, state.modifierIndices.reverse, state.repeatedIndices.reverse, state.targetIndex⟩

def decodeClass : Nat → TokenClass
  | 1 => .openAngle
  | 2 => .closeAngle
  | 3 => .openParen
  | 4 => .closeParen
  | 5 => .openBracket
  | 6 => .closeBracket
  | 7 => .openBrace
  | 8 => .closeBrace
  | 9 => .templateStart
  | 10 => .templateEnd
  | 11 => .dot
  | 12 => .funKeyword
  | 13 => .classKeyword
  | 14 => .objectKeyword
  | 15 => .interfaceKeyword
  | 16 => .valKeyword
  | 17 => .varKeyword
  | 18 => .typealiasKeyword
  | _ => .other

def decodeToken (word : Nat) : PrefixToken :=
  ⟨decodeClass (word % 256), (word / 256) % 256, (word / 65536) % 2 == 1⟩

def modifier (kind : TokenClass) (keyword : Nat) : PrefixToken :=
  ⟨kind, keyword, true⟩

def plain (kind : TokenClass) (keyword : Nat := 0) : PrefixToken :=
  ⟨kind, keyword, false⟩

theorem opening_delimiter_is_inside_before_its_token :
    (({} : Depth).step .openParen).isTopLevel = false := rfl

theorem closing_outer_delimiter_returns_to_top_level_before_its_token :
    (({ paren := 1 } : Depth).step .closeParen).isTopLevel = true := rfl

theorem repeat_scan_selects_the_later_duplicate :
    scan [modifier .other 7, modifier .other 7, plain .classKeyword 30] 0 =
      ⟨2, [0], [1], none⟩ := by
  native_decide

theorem qualified_modifier_keywords_are_not_prefix_modifiers :
    scan [modifier .other 7, plain .dot, modifier .other 8, plain .classKeyword 30] 0 =
      ⟨3, [], [], none⟩ := by
  native_decide

theorem nested_annotation_tokens_do_not_end_or_enter_the_prefix :
    scan [plain .openParen, modifier .other 7, plain .closeParen, modifier .other 8,
      plain .classKeyword 30] 0 =
      ⟨4, [3], [], none⟩ := by
  native_decide

theorem fun_interface_inserts_fun_before_the_interface_boundary :
    scan [modifier .other 1, modifier .funKeyword 9, plain .interfaceKeyword 10] 0 =
      ⟨2, [0, 1], [], none⟩ := by
  native_decide

theorem fun_before_another_keyword_is_a_boundary :
    scan [modifier .other 1, modifier .funKeyword 9, modifier .other 2, plain .interfaceKeyword 10] 0 =
      ⟨1, [0], [], none⟩ := by
  native_decide

theorem target_matching_precedes_the_declaration_boundary :
    scan [modifier .other 7, plain .classKeyword 30] 30 =
      ⟨1, [0], [], some 1⟩ := by
  native_decide


theorem target_lookup_does_not_use_the_fun_interface_continuation :
    scan [modifier .other 1, modifier .funKeyword 9, plain .interfaceKeyword 10,
      modifier .other 7] 7 =
      ⟨1, [0], [], none⟩ := by
  native_decide

theorem tokens_without_keyword_identity_do_not_match_or_stop :
    scan [modifier .other 7, plain .interfaceKeyword 0, modifier .other 8] 30 =
      ⟨3, [0, 2], [], none⟩ := by
  native_decide

end ParserProofs.ASTDeclarationModifierPrefix
