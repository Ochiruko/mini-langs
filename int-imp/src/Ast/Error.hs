-- | Errors about the surface AST, from parsing and typechecking.
module Ast.Error
  ( Level (..),
    Cause (..),
    ErrorTree (..),
    leaf,
    message,
    render,
  )
where

import Ast (Name, Pos (..), Span (..))
import Text.Megaparsec (ShowErrorComponent (..))

-- | The kind of node an error is about.
data Level = LProgram | LFn | LStmt | LExpr
  deriving (Show, Eq, Ord)

-- | What went wrong at a node.
data Cause
  = -- | Nothing is wrong with the node itself: the errors are in its children.
    CChildren
  | -- | A syntax error, in megaparsec's words.
    CSyntax String
  | -- | The program has no @(main ...)@.
    CMissingMain
  | -- | A second @(main ...)@.
    CDuplicateMain
  | -- | @set@ or @return@ where an expression was expected.
    CStmtInExpr Name
  deriving (Show, Eq, Ord)

-- | An error at a node, with errors from inside it as children.
data ErrorTree = ErrorTree
  { level :: Level,
    errSpan :: Span,
    cause :: Cause,
    children :: [ErrorTree]
  }
  deriving (Show, Eq, Ord)

-- | An error with no children.
leaf :: Level -> Span -> Cause -> ErrorTree
leaf l s c = ErrorTree l s c []

-- | So the parser can raise an 'ErrorTree' with 'Text.Megaparsec.customFailure'.
instance ShowErrorComponent ErrorTree where
  showErrorComponent = message

-- | A one-line description of the error at a node, without its children.
message :: ErrorTree -> String
message t = case cause t of
  CChildren -> "in " ++ levelName (level t)
  CSyntax m -> unwords (lines m)
  CMissingMain -> "missing (main ...)"
  CDuplicateMain -> "multiple (main ...) definitions"
  CStmtInExpr n -> show n ++ " is a statement, not an expression"

levelName :: Level -> String
levelName LProgram = "program"
levelName LFn = "function"
levelName LStmt = "statement"
levelName LExpr = "expression"

-- | Render an error tree for the user, given the source it is about. Each
-- node gets a @line:col@ header, nested under its parent; leaves also show
-- the source line they point at.
--
-- > 3:11: "set" is a statement, not an expression
-- >   3 |   (set x (set y 1))
-- >     |           ^^^
render :: String -> ErrorTree -> String
render src = unlines . go ""
  where
    srcLines = lines src

    go ind t =
      (ind ++ showPos (spanStart (errSpan t)) ++ ": " ++ message t)
        : (if null (children t) then map (ind ++) (excerpt (errSpan t)) else [])
        ++ concatMap (go (ind ++ "  ")) (children t)

    showPos (Pos _ l c) = show l ++ ":" ++ show c

    excerpt (Span (Pos _ l c) (Pos _ l' c'))
      | l < 1 || l > length srcLines = []
      | otherwise =
          let text = srcLines !! (l - 1)
              lastCol = if l' == l then c' - 1 else length text
              gutter = show l
              pad = replicate (length gutter) ' '
           in [ "  " ++ gutter ++ " | " ++ text,
                "  " ++ pad ++ " | " ++ replicate (c - 1) ' ' ++ replicate (max 1 (lastCol - c + 1)) '^'
              ]
