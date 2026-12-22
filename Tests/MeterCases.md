# Meter changes

These are executable examples for `Tests/RegroupTests.swift`. Each row starts on a known downbeat. Read the result left to right. Slashes denote time signatures, spaces separate measures, and a comma in the repeat column means alternation.

Each passage has a locked bar before it and a locked bar after it. **Auto** uses the suggestion. **All** runs to the next lock. A number stops before that original measure within the passage. The result includes unchanged bars after the stopping point. The test also checks every sixteenth position against the input as the tempo drifts.

| Example | Original | First | Repeat | Stop | Expected |
|---|---|---|---|---|---|
| Two-beat turnaround in common time | 4/4 4/4 4/4 4/4 | 2/4 | 4/4 | Auto | 2/4 4/4 4/4 4/4 2/4 |
| Six-beat verse entrance | 6/4 4/4 4/4 | 2/4 | 4/4 | Auto | 2/4 4/4 4/4 4/4 |
| Later two-beat bar absorbs the shift | 4/4 4/4 2/4 4/4 | 2/4 | 4/4 | Auto | 2/4 4/4 4/4 4/4 |
| Later six-beat bar absorbs the shift | 4/4 4/4 6/4 4/4 | 2/4 | 4/4 | Auto | 2/4 4/4 4/4 4/4 4/4 |
| Rejoin before the chorus | 4/4 4/4 4/4 4/4 4/4 | 2/4 | 4/4 | 4 | 2/4 4/4 4/4 2/4 4/4 4/4 |
| Rejoin before an intact waltz | 4/4 4/4 4/4 3/4 3/4 | 2/4 | 4/4 | Auto | 2/4 4/4 4/4 2/4 3/4 3/4 |
| Three-beat break | 4/4 4/4 4/4 | 3/4 | 4/4 | Auto | 3/4 4/4 4/4 1/4 |
| One-beat pickup | 4/4 4/4 4/4 | 1/4 | 4/4 | Auto | 1/4 4/4 4/4 3/4 |
| Five-beat extension | 4/4 4/4 4/4 | 5/4 | 4/4 | Auto | 5/4 4/4 3/4 |
| Six-beat extension | 4/4 4/4 4/4 4/4 | 6/4 | 4/4 | Auto | 6/4 4/4 4/4 2/4 |
| Seven-beat bridge | 4/4 4/4 4/4 4/4 | 7/4 | 4/4 | All | 7/4 4/4 4/4 1/4 |
| Draw one beat from next bar | 4/4 4/4 1/4 4/4 | 5/4 | 4/4 | Auto | 5/4 4/4 4/4 |
| Rejoin after three-beat compensation | 4/4 4/4 3/4 4/4 | 3/4 | 4/4 | Auto | 3/4 4/4 4/4 4/4 |
| Resolve the offset with a late pickup | 4/4 4/4 1/4 4/4 | 1/4 | 4/4 | Auto | 1/4 4/4 4/4 4/4 |
| Bridge before a new denominator | 4/4 4/4 7/8 5/8 | 2/4 | 4/4 | Auto | 2/4 4/4 2/4 7/8 5/8 |
| Waltz phrase hidden in common time | 4/4 4/4 4/4 | 3/4 | 3/4 | Auto | 3/4 3/4 3/4 3/4 |
| Common time hidden in a waltz | 3/4 3/4 3/4 3/4 | 4/4 | 4/4 | Auto | 4/4 4/4 4/4 |
| Short waltz measure | 3/4 3/4 3/4 | 2/4 | 3/4 | Auto | 2/4 3/4 3/4 1/4 |
| Waltz pickup and response | 3/4 3/4 3/4 | 1/4 | 3/4 | Auto | 1/4 3/4 3/4 2/4 |
| Four-beat waltz ending | 3/4 3/4 3/4 | 4/4 | 3/4 | All | 4/4 3/4 2/4 |
| Two-step into a waltz | 2/4 2/4 2/4 2/4 | 2/4 | 3/4 | All | 2/4 3/4 3/4 |
| Common time into a march | 4/4 4/4 4/4 | 4/4 | 2/4 | All | 4/4 2/4 2/4 2/4 2/4 |
| March in four | 2/4 2/4 2/4 2/4 | 4/4 | 4/4 | All | 4/4 4/4 |
| Waltz in six | 3/4 3/4 3/4 3/4 | 6/4 | 6/4 | All | 6/4 6/4 |
| Three plus two | 5/4 5/4 | 3/4 | 2/4,3/4 | All | 3/4 2/4 3/4 2/4 |
| Two plus three | 5/4 5/4 | 2/4 | 3/4,2/4 | All | 2/4 3/4 2/4 3/4 |
| Seven as four and three | 7/4 7/4 | 4/4 | 3/4,4/4 | All | 4/4 3/4 4/4 3/4 |
| Seven as three and four | 7/4 7/4 | 3/4 | 4/4,3/4 | All | 3/4 4/4 3/4 4/4 |
| Progressive riff in five | 4/4 4/4 4/4 4/4 4/4 | 5/4 | 5/4 | All | 5/4 5/4 5/4 5/4 |
| Fifteen-pulse phrase | 5/4 5/4 5/4 | 4/4 | 4/4,4/4,3/4 | All | 4/4 4/4 4/4 3/4 |
| One beat short of two fours | 7/4 4/4 | 3/4 | 4/4 | Auto | 3/4 4/4 4/4 |
| Common time to compound duple | 4/4 4/4 4/4 | 6/8 | 6/8 | All | 6/8 6/8 6/8 6/8 |
| Compound duple to common time | 6/8 6/8 6/8 6/8 | 4/4 | 4/4 | All | 4/4 4/4 4/4 |
| Compound duple to waltz | 6/8 6/8 | 3/4 | 3/4 | All | 3/4 3/4 |
| Waltz to compound duple | 3/4 3/4 | 6/8 | 6/8 | All | 6/8 6/8 |
| One eighth pickup | 6/8 6/8 6/8 | 1/8 | 6/8 | Auto | 1/8 6/8 6/8 5/8 |
| Dotted-quarter pickup | 6/8 6/8 6/8 | 3/8 | 6/8 | Auto | 3/8 6/8 6/8 3/8 |
| Shortened compound phrase | 6/8 6/8 6/8 | 5/8 | 6/8 | Auto | 5/8 6/8 6/8 1/8 |
| Extra eighth in a riff | 6/8 6/8 6/8 | 7/8 | 6/8 | Auto | 7/8 6/8 5/8 |
| Six plus nine | 5/8 5/8 5/8 | 6/8 | 9/8 | All | 6/8 9/8 |
| Twelve as two sixes | 12/8 12/8 | 6/8 | 6/8 | All | 6/8 6/8 6/8 6/8 |
| Paired sixes in twelve | 6/8 6/8 6/8 6/8 | 12/8 | 12/8 | All | 12/8 12/8 |
| Triple compound subdivision | 9/8 9/8 | 3/8 | 3/8 | All | 3/8 3/8 3/8 3/8 3/8 3/8 |
| Balkan five and seven | 6/8 6/8 6/8 6/8 | 5/8 | 7/8,5/8 | All | 5/8 7/8 5/8 7/8 |
| Seven and five reversed | 6/8 6/8 6/8 6/8 | 7/8 | 5/8,7/8 | All | 7/8 5/8 7/8 5/8 |
| Seven with a two-beat head | 7/8 7/8 | 2/8 | 2/8,3/8,2/8 | All | 2/8 2/8 3/8 2/8 2/8 3/8 |
| Odd eighth back into fours | 4/4 4/4 4/4 | 7/8 | 4/4 | All | 7/8 4/4 4/4 1/8 |
| Eighth pickup into quarter-note bars | 4/4 4/4 | 1/8 | 4/4 | All | 1/8 4/4 7/8 |
| Five eighths into three quarters | 3/4 3/4 3/4 | 5/8 | 3/4 | All | 5/8 3/4 3/4 1/8 |
| Changing denominators inside a phrase | 3/4 3/4 3/4 3/4 | 2/4 | 6/8,4/4,3/4 | All | 2/4 6/8 4/4 3/4 |
| Cut time into fours | 2/2 2/2 | 4/4 | 4/4 | All | 4/4 4/4 |
| Two broad beats per bar | 4/4 4/4 | 2/2 | 2/2 | All | 2/2 2/2 |
| Half-note pickup | 2/2 2/2 2/2 | 1/2 | 2/2 | Auto | 1/2 2/2 2/2 1/2 |
| Three halves as two waltzes | 3/2 3/2 | 3/4 | 3/4 | All | 3/4 3/4 3/4 3/4 |
| Quarter pickup into cut time | 2/2 2/2 | 1/4 | 2/2 | All | 1/4 2/2 3/4 |
| Sixteenth pickup | 4/4 4/4 | 1/16 | 4/4 | All | 1/16 4/4 15/16 |
| Uneven funk break | 4/4 4/4 | 7/16 | 9/16,7/16 | All | 7/16 9/16 7/16 9/16 |
| Thirteen sixteenths | 13/16 13/16 | 3/16 | 3/16,3/16,4/16,3/16 | All | 3/16 3/16 3/16 4/16 3/16 3/16 3/16 4/16 |
| Last beat crosses the old bar line | 15/16 15/16 15/16 | 14/16 | 15/16 | Auto | 14/16 15/16 15/16 1/16 |
| Sixteenth pickup into compound time | 6/8 6/8 | 3/16 | 6/8 | All | 3/16 6/8 9/16 |
| Isolated 3/4 between 4/4 bars | 4/4 3/4 4/4 | 3/4 | 4/4 | All | 3/4 4/4 4/4 |
| Preserve a repeated odd section | 4/4 4/4 5/4 5/4 | 3/4 | 4/4 | Auto | 3/4 4/4 1/4 5/4 5/4 |
| Six-then-four shifts into an existing six | 4/4 4/4 6/4 4/4 | 6/4 | 4/4 | Auto | 6/4 4/4 4/4 4/4 |
| Rejoin before a compound coda | 4/4 4/4 4/4 6/8 6/8 | 3/4 | 4/4 | 4 | 3/4 4/4 4/4 1/4 6/8 6/8 |
