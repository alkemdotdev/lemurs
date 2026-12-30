import Lemurs.NES.Games.SMB1.Opening
import Lemurs.Core.Fixture

open Lean Lemurs.NES.Games.SMB1.Opening

-- Pin every measured row, including changes too small to show in the chart.
private def comparisonSHA := "aea9bd79a55c3843b1c6ba7ad0fbb7974cb9857318c7f10e267b1cac3f3e4b2b"

def main : IO Unit := do
  let data := include_str "opening-comparison.csv"
  Lemurs.Fixture.verify data.toUTF8 "opening-comparison.csv" comparisonSHA
  let rows ← IO.ofExcept (samples data)
  let line ← (← IO.getStdin).getLine
  let response ← IO.ofExcept (check rows line)
  IO.println (toJson response).compress
