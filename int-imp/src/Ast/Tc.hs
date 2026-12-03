module Ast.Tc (check) where

import Ast
import Ast.Error

-- | Typecheck an AST program.
check :: Program Span -> Either ErrorTree (Program Span)
check = checkProgram

checkProgram :: Program Span -> Either ErrorTree (Program Span)
checkProgram = undefined

checkStmt :: Stmt Span -> Either ErrorTree (Program Span)
checkStmt = undefined

checkExpr :: Expr Span -> Either ErrorTree (Program Span)
checkExpr = undefined
