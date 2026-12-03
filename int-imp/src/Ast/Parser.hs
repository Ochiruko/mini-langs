module Ast.Parser (parse) where

import Ast
import Ast.Error
import Control.Monad (void, when)
import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Foldable (toList)
import Text.Megaparsec hiding (Pos, parse)
import qualified Text.Megaparsec as M
import Text.Megaparsec.Char
import qualified Text.Megaparsec.Char.Lexer as L

-- | Our own failures are raised as 'ErrorTree's with 'customFailure'.
type Parser = Parsec ErrorTree String

-- | Parse source text into an AST annotated with source spans.
parse :: String -> Either ErrorTree (Program Span)
parse src = either (Left . fromBundle) Right (M.parse (sc *> program <* eof) "" src)

-- | Turn megaparsec's errors into an 'ErrorTree'. Our own errors come back
-- as raised; megaparsec's syntax errors become 'CSyntax' leaves at the
-- position where they happened.
fromBundle :: ParseErrorBundle String ErrorTree -> ErrorTree
fromBundle b = case map toTree errs of
  [t] -> t
  ts@(t : _) -> ErrorTree LProgram (errSpan t) CChildren ts
  [] -> leaf LProgram (Span (Pos 0 1 1) (Pos 0 1 1)) (CSyntax "unknown error")
  where
    (errs, _) = attachSourcePos errorOffset (toList (bundleErrors b)) (bundlePosState b)
    toTree (FancyError _ xs, _) | [ErrorCustom t] <- toList xs = t
    toTree (e, p) =
      let at = Pos (errorOffset e) (unPos (sourceLine p)) (unPos (sourceColumn p))
       in leaf LProgram (Span at at) (CSyntax (parseErrorTextPretty e))

-- Lexing ---------------------------------------------------------------------

-- | Whitespace and @;@ line comments.
sc :: Parser ()
sc = L.space space1 (L.skipLineComment ";") empty

lexeme :: Parser a -> Parser a
lexeme = L.lexeme sc

symbol :: String -> Parser ()
symbol = void . L.symbol sc

parens :: Parser a -> Parser a
parens = between (symbol "(") (symbol ")")

-- | A parenthesized form that stops at its closing @)@, leaving the
-- whitespace after it for 'spanned' to skip.
form :: Parser a -> Parser a
form p = symbol "(" *> p <* char ')'

-- | The current position.
pos :: Parser Pos
pos = do
  offset <- getOffset
  p <- getSourcePos
  pure (Pos offset (unPos (sourceLine p)) (unPos (sourceColumn p)))

-- | Run @p@, which must not consume trailing whitespace, give its result the
-- span it covered, then skip the whitespace.
spanned :: Parser (Span -> a) -> Parser a
spanned p = do
  start <- pos
  f <- p
  end <- pos
  f (Span start end) <$ sc

isNameChar :: Char -> Bool
isNameChar c = isAsciiUpper c || isAsciiLower c || isDigit c || c `elem` "-'?_"

-- | A name, without trailing whitespace: its first character is not a digit
-- or @-@.
nameTok :: Parser Name
nameTok = ((:) <$> satisfy start <*> takeWhileP Nothing isNameChar) <?> "name"
  where
    start c = isNameChar c && not (isDigit c) && c /= '-'

name :: Parser Name
name = lexeme nameTok

-- | A specific name, such as a keyword.
keyword :: String -> Parser ()
keyword k = try (name >>= \n -> when (n /= k) (fail ("expected " ++ show k))) <?> show k

-- | @0xN@, @0dN@, @0bN@ or @N@, each optionally preceded by @-@, without
-- trailing whitespace.
literalTok :: Parser Integer
literalTok = (signed <*> body <* notFollowedBy (satisfy isNameChar)) <?> "literal"
  where
    signed = (negate <$ char '-') <|> pure id
    body =
      choice
        [ try (string "0x" *> L.hexadecimal),
          try (string "0d" *> L.decimal),
          try (string "0b" *> L.binary),
          L.decimal
        ]

-- Grammar --------------------------------------------------------------------

-- | A top-level item after @out@: a function or @main@.
data Item = IFn (Fn Span) | IMain Span [Stmt Span]

-- | @out@ comes first, then functions and exactly one @main@ in any order.
program :: Parser (Program Span)
program = do
  outs <- parens (keyword "out" *> many name)
  start <- pos
  items <- many item
  end <- pos
  case [(s, b) | IMain s b <- items] of
    [(_, body)] -> pure (Program outs body [f | IFn f <- items])
    [] -> customFailure (leaf LProgram (Span start end) CMissingMain)
    _ : (s, _) : _ -> customFailure (leaf LProgram s CDuplicateMain)

item :: Parser Item
item = spanned . form $ (keyword "fn" *> fnRest) <|> (keyword "main" *> mainRest)
  where
    fnRest = (\n ps b a -> IFn (Fn a n ps b)) <$> name <*> parens (many name) <*> many stmt
    mainRest = flip IMain <$> many stmt

stmt :: Parser (Stmt Span)
stmt = spanned . form $ do
  h <- name
  case h of
    "set" -> (\x e a -> SSet a x e) <$> name <*> expr
    "return" -> flip SReturn <$> expr
    "zero?" -> (\p t f a -> SIfZero a p t f) <$> expr <*> block <*> block
    _ -> (\args a -> SCall a h args) <$> many expr
  where
    block = parens (many stmt)

expr :: Parser (Expr Span)
expr = spanned $ choice [flip EVar <$> nameTok, flip ELit <$> literalTok, form call]
  where
    call = do
      start <- pos
      h <- nameTok
      end <- pos
      sc
      when (h `elem` ["set", "return"]) $
        customFailure (leaf LExpr (Span start end) (CStmtInExpr h))
      if h == "zero?"
        then (\p t f a -> EZero a p t f) <$> expr <*> expr <*> expr
        else (\args a -> ECall a h args) <$> many expr
