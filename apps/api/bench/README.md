# How much the api holds, and what it adds

`bun apps/api/bench/load.mjs postgres://postgres:postgres@localhost:55432/<an empty database> 5,20,50,100`: the real api and
the real Postgres, fake ElevenLabs and Claude that take their usual time. Nothing leaves the machine, nothing is billed.

Three ways take turns, dictation after dictation, in the same run: the old one, the old one again, and the new one. The paces
are those of the three together. What separates the two old ones is the noise of the machine: if it is more than what is looked
for, the run proves nothing. Each way has its own api, so its own processor time. The gate is in `tasks/thin-app/plan.md`.

| Option | What |
|---|---|
| `--new <binary or image>` | The server to judge; without it, the one of this checkout, built by `cargo` |
| `--old <binary or image>` | The server it is compared to; without it, the same one, asked the old way |
| `--seconds 60` | How long each pace lasts (20 by default): a third of the dictations go to each way |
| `--throwaway` | Says that a database elsewhere than on this machine is made to be thrown away |

A database that has a table is refused, flag or not, before anything is written in it.

On the VPS, with `bun` installed, and without Rust. An image is run on the machine's own network, which Docker gives on Linux
only; it must be there already, and know `souffle-api migrate`.

```sh
docker run -d --rm --name load-pg -e POSTGRES_PASSWORD=postgres -p 127.0.0.1:55432:5432 postgres:17
until docker exec load-pg pg_isready -q -h 127.0.0.1; do sleep 1; done
bun load.mjs postgres://postgres:postgres@127.0.0.1:55432/postgres 5 --seconds 60 --old souffle-api:<before> --new souffle-api:<after>
docker stop load-pg
```

`load.mjs` and `api.mjs` are all it needs. It takes the ports 8971 to 8973, on 127.0.0.1.

Measured on 2026-12-16 (M-series Mac, Postgres in Docker, other work running beside), one way only:

| Dictations a second | Added to the token, half of them / 95 % | Added to the text | Processor time of the api, each |
|---|---|---|---|
| 5 | 7 / 11 ms | 9 / 14 ms | 2.3 ms |
| 50 | 4 / 6 ms | 6 / 8 ms | 1.5 ms |
| 100 | 4 / 8 ms | 5 / 10 ms | 1.3 ms |
| 200 | 0.5 / 4.2 s | 0.9 / 4.7 s | 1.3 ms |

Past about 150 a second requests queue and nothing is refused: who does not pay shares one budget, so those decisions are made
one at a time (`usage::budget::one_decision_at_a_time`). Not measured on the VPS, whose two cores are slower. The limit met
first is elsewhere: how many live transcriptions ElevenLabs lets one account hold at once.
