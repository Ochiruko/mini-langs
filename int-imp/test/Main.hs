module Main (main) where

import Ast
import Ast.Error
import qualified Ast.Parser as Parser
import Data.Either (isLeft)
import Test.Hspec

-- | Parse, then drop source spans so results can be compared structurally.
parse :: String -> Either ErrorTree (Program ())
parse src = (() <$) <$> Parser.parse src

-- | Parse a program whose @main@ is the given statements.
mainOf :: String -> Either ErrorTree [Stmt ()]
mainOf body = progMain <$> parse ("(out)(main " ++ body ++ ")")

-- | Parse a single expression, via @(set x e)@ in @main@.
exprOf :: String -> Either ErrorTree (Expr ())
exprOf e = do
  stmts <- mainOf ("(set x " ++ e ++ ")")
  case stmts of
    [SSet _ _ e'] -> Right e'
    other -> error ("unexpected shape: " ++ show other)

-- | The cause of a parse error, if any.
causeOf :: String -> Either Cause (Program ())
causeOf src = either (Left . cause) Right (parse src)

-- | Flip an 'Either', to inspect the error side.
swap :: Either a b -> Either b a
swap = either Right Left

-- | A span between two @(offset, line, column)@ positions.
sp :: (Int, Int, Int) -> (Int, Int, Int) -> Span
sp (o1, l1, c1) (o2, l2, c2) = Span (Pos o1 l1 c1) (Pos o2 l2 c2)

main :: IO ()
main = hspec $ do
  describe "Parser: program" $ do
    it "parses a minimal program" $
      parse "(out)(main)" `shouldBe` Right (Program [] [] [])
    it "parses out variables" $
      progOuts <$> parse "(out a b c)(main)" `shouldBe` Right ["a", "b", "c"]
    it "parses a function definition" $
      progFns <$> parse "(out)(fn f (a b) (return a))(main)"
        `shouldBe` Right [Fn () "f" ["a", "b"] [SReturn () (EVar () "a")]]
    it "accepts main before functions" $
      map fnName . progFns <$> parse "(out)(main)(fn f ())" `shouldBe` Right ["f"]
    it "accepts functions before main" $
      map fnName . progFns <$> parse "(out)(fn f ())(main)" `shouldBe` Right ["f"]
    it "rejects a missing main" $
      causeOf "(out)(fn f ())" `shouldBe` Left CMissingMain
    it "rejects two mains" $
      causeOf "(out)(main)(main)" `shouldBe` Left CDuplicateMain
    it "rejects a missing out" $
      parse "(main)" `shouldSatisfy` isLeft
    it "rejects trailing garbage" $
      parse "(out)(main))" `shouldSatisfy` isLeft
    it "ignores comments and whitespace" $
      parse ";c\n(out ; x\n a)\n\n(main ; y\n (set a 1))"
        `shouldBe` Right (Program ["a"] [SSet () "a" (ELit () 1)] [])

  describe "Parser: statements" $ do
    it "parses a call" $
      mainOf "(foo 1 x)" `shouldBe` Right [SCall () "foo" [ELit () 1, EVar () "x"]]
    it "parses set" $
      mainOf "(set x 1)" `shouldBe` Right [SSet () "x" (ELit () 1)]
    it "parses return" $
      mainOf "(return 1)" `shouldBe` Right [SReturn () (ELit () 1)]
    it "parses zero?" $
      mainOf "(zero? p ((return 0)) ())"
        `shouldBe` Right [SIfZero () (EVar () "p") [SReturn () (ELit () 0)] []]
    it "rejects zero? with one branch" $
      mainOf "(zero? p ((return 0)))" `shouldSatisfy` isLeft

  describe "Parser: expressions" $ do
    it "parses a variable" $
      exprOf "y" `shouldBe` Right (EVar () "y")
    it "parses nested calls" $
      exprOf "(add 1 (mul 2 3))"
        `shouldBe` Right (ECall () "add" [ELit () 1, ECall () "mul" [ELit () 2, ELit () 3]])
    it "parses zero?" $
      exprOf "(zero? p 1 2)" `shouldBe` Right (EZero () (EVar () "p") (ELit () 1) (ELit () 2))
    it "rejects zero? with two operands" $
      exprOf "(zero? p 1)" `shouldSatisfy` isLeft
    it "rejects set" $
      either (Left . cause) Right (exprOf "(set y 1)") `shouldBe` Left (CStmtInExpr "set")
    it "rejects return" $
      either (Left . cause) Right (exprOf "(return 1)") `shouldBe` Left (CStmtInExpr "return")

  describe "Parser: literals" $ do
    it "parses decimal" $ exprOf "42" `shouldBe` Right (ELit () 42)
    it "parses 0d" $ exprOf "0d42" `shouldBe` Right (ELit () 42)
    it "parses hex" $ exprOf "0x2a" `shouldBe` Right (ELit () 42)
    it "parses uppercase hex digits" $ exprOf "0xFF" `shouldBe` Right (ELit () 255)
    it "parses binary" $ exprOf "0b101" `shouldBe` Right (ELit () 5)
    it "parses zero" $ exprOf "0" `shouldBe` Right (ELit () 0)
    it "parses negative decimal" $ exprOf "-5" `shouldBe` Right (ELit () (-5))
    it "parses negative hex" $ exprOf "-0x10" `shouldBe` Right (ELit () (-16))
    it "rejects an empty hex literal" $ exprOf "0x" `shouldSatisfy` isLeft
    it "rejects a bad binary digit" $ exprOf "0b102" `shouldSatisfy` isLeft
    it "rejects a literal followed by name characters" $ exprOf "12ab" `shouldSatisfy` isLeft
    it "rejects a lone minus" $ exprOf "-" `shouldSatisfy` isLeft

  describe "Parser: names" $ do
    it "accepts punctuation" $
      exprOf "a-b'c?d_9" `shouldBe` Right (EVar () "a-b'c?d_9")
    it "rejects a leading digit" $
      mainOf "(1a 2)" `shouldSatisfy` isLeft

  describe "Parser: spans" $ do
    -- Columns:  1234567890123456789012
    let src = "(out)\n(main\n  (set x  (f 1  -2) ) ; c\n)\n(fn g ()\n  (return x))"
        parsed = Parser.parse src
    it "spans a statement from its ( to its ), excluding trailing space and comments" $
      map stmtAnn . progMain <$> parsed `shouldBe` Right [sp (14, 3, 3) (33, 3, 22)]
    it "spans nested expressions" $
      case progMain <$> parsed of
        Right [SSet _ _ e@(ECall _ _ [a, b])] -> do
          exprAnn e `shouldBe` sp (22, 3, 11) (31, 3, 20)
          exprAnn a `shouldBe` sp (25, 3, 14) (26, 3, 15)
          exprAnn b `shouldBe` sp (28, 3, 17) (30, 3, 19)
        other -> expectationFailure (show other)
    it "spans a function across lines" $
      map fnAnn . progFns <$> parsed `shouldBe` Right [sp (40, 5, 1) (62, 6, 14)]

  describe "Parser: errors" $ do
    it "points a duplicate main at the second one" $
      errSpan <$> swap (Parser.parse "(out)\n(main)\n(main\n)")
        `shouldBe` Right (sp (13, 3, 1) (20, 4, 2))
    it "points set-as-expression at the set" $
      swap (Parser.parse "(out)(main (set x (set y 1)))")
        `shouldBe` Right (leaf LExpr (sp (19, 1, 20) (22, 1, 23)) (CStmtInExpr "set"))
    it "turns megaparsec syntax errors into CSyntax leaves" $
      case swap (Parser.parse "(out)\n(main (set x 1)") of
        Right (ErrorTree LProgram s (CSyntax _) []) -> s `shouldBe` sp (21, 2, 16) (21, 2, 16)
        other -> expectationFailure (show other)
    it "renders with a source excerpt" $
      let src = "(out)\n(main\n  (set x (set y 1)))"
       in either (render src) (const "parsed") (Parser.parse src)
            `shouldBe` unlines
              [ "3:11: \"set\" is a statement, not an expression",
                "  3 |   (set x (set y 1)))",
                "    |           ^^^"
              ]
    it "renders children nested under their parent" $
      render "" (ErrorTree LFn (sp (0, 1, 1) (4, 1, 5)) CChildren [leaf LStmt (sp (1, 1, 2) (2, 1, 3)) CMissingMain])
        `shouldBe` unlines ["1:1: in function", "  1:2: missing (main ...)"]

  describe "examples/tour.imp" $
    it "parses" $ do
      src <- readFile "examples/tour.imp"
      case parse src of
        Left err -> expectationFailure (render src err)
        Right p -> do
          progOuts p `shouldBe` ["result", "flag", "big"]
          map fnName (progFns p)
            `shouldBe` ["bump'", "store-flag", "fact", "eq3?", "sign-or-zero", "nonzero-or-1"]
