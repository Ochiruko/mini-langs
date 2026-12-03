module Main (main) where

import qualified Ast.Error as Error
import qualified Ast.Parser as Parser
import qualified Ast.Tc as Tc
import qualified AstToSsa
import qualified MachToX64
import qualified SsaToMach
import qualified X64

main :: IO ()
main =
  case Parser.parse src >>= Tc.check of
    Left err -> putStr (Error.render src err)
    Right ast ->
      print (MachToX64.translate (SsaToMach.translate (AstToSsa.translate ast)) :: X64.Program)
  where
    src = ""
