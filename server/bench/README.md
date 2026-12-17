# How much the api holds

`bun server/bench/load.mjs postgres://postgres:postgres@localhost:55432/<an empty database> 5,20,50,100,200`: the real api and
the real Postgres, fake ElevenLabs and Claude that take their usual time. Nothing leaves the Mac, nothing is billed.

Measured on 2026-12-16 (M-series Mac, Postgres in Docker, other work running beside):

| Dictations a second | Added to the token, half of them / 95 % | Added to the text | Processor time of the api, each |
|---|---|---|---|
| 5 | 7 / 11 ms | 9 / 14 ms | 2.3 ms |
| 50 | 4 / 6 ms | 6 / 8 ms | 1.5 ms |
| 100 | 4 / 8 ms | 5 / 10 ms | 1.3 ms |
| 200 | 0.5 / 4.2 s | 0.9 / 4.7 s | 1.3 ms |

Past about 150 a second requests queue and nothing is refused: who does not pay shares one budget, so those decisions are made
one at a time (`usage::budget::one_decision_at_a_time`). Not measured on the VPS, whose two cores are slower. The limit met
first is elsewhere: how many live transcriptions ElevenLabs lets one account hold at once.
