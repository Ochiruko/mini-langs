{-# LANGUAGE DeriveTraversable #-}

module Ast
  ( Name,
    Pos (..),
    Span (..),
    Program (..),
    Fn (..),
    Stmt (..),
    Expr (..),
    stmtAnn,
    exprAnn,
  )
where

-- | An identifier: a variable or function name.
type Name = String

-- | A position in the source: the 0-based character offset from the start,
-- and the 1-based line and column it falls on.
data Pos = Pos
  { posOffset :: Int,
    posLine :: Int,
    posCol :: Int
  }
  deriving (Show, Eq, Ord)

-- | The source a node covers: from 'spanStart' up to, but not including,
-- 'spanEnd'.
data Span = Span
  { spanStart :: Pos,
    spanEnd :: Pos
  }
  deriving (Show, Eq, Ord)

-- | Surface AST for int-imp. Every node carries an annotation of type @a@:
-- the parser produces @'Program' 'Span'@.
--
-- > (out outvar1 ... outvarn)
-- > (main s1 ... sn)
-- > functions...
data Program a = Program
  { progOuts :: [Name],
    progMain :: [Stmt a],
    progFns :: [Fn a]
  }
  deriving (Show, Eq, Functor, Foldable, Traversable)

-- | @(fn name (arg1 ... argn) s1 ... sn)@
data Fn a = Fn
  { fnAnn :: a,
    fnName :: Name,
    fnParams :: [Name],
    fnBody :: [Stmt a]
  }
  deriving (Show, Eq, Functor, Foldable, Traversable)

-- | A statement: a call, @set@, @return@, or @zero?@.
data Stmt a
  = -- | @(foo e1 ... en)@
    SCall a Name [Expr a]
  | -- | @(set x e)@
    SSet a Name (Expr a)
  | -- | @(return e)@
    SReturn a (Expr a)
  | -- | @(zero? p (t1 ... tn) (f1 ... fm))@: the first branch runs if @p@ is 0.
    SIfZero a (Expr a) [Stmt a] [Stmt a]
  deriving (Show, Eq, Functor, Foldable, Traversable)

-- | An expression: a name, a literal, a call, or @zero?@.
data Expr a
  = -- | A variable reference.
    EVar a Name
  | -- | A literal. Kept as 'Integer' because behavior outside the 32-bit
    -- range is not yet specified.
    ELit a Integer
  | -- | @(f e1 ... en)@
    ECall a Name [Expr a]
  | -- | @(zero? p t f)@: evaluates @t@ if @p@ is 0, otherwise @f@.
    EZero a (Expr a) (Expr a) (Expr a)
  deriving (Show, Eq, Functor, Foldable, Traversable)

-- | A statement's own annotation.
stmtAnn :: Stmt a -> a
stmtAnn (SCall a _ _) = a
stmtAnn (SSet a _ _) = a
stmtAnn (SReturn a _) = a
stmtAnn (SIfZero a _ _ _) = a

-- | An expression's own annotation.
exprAnn :: Expr a -> a
exprAnn (EVar a _) = a
exprAnn (ELit a _) = a
exprAnn (ECall a _ _) = a
exprAnn (EZero a _ _ _) = a
