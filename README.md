# Souffle

Voice typing for the Mac, made in France for French first. Hold `fn`, speak, release: well-written text lands
at the cursor, in the tone of the app you are in.

| Folder | What |
|---|---|
| [`apps/macos`](apps/macos) | The Mac app (Swift, no Xcode project) |
| [`docs`](docs) | Architecture, roadmap, install guide |
| [`tasks`](tasks) | One folder per piece of work: plan, exploration, review |

```sh
make test   # tests
make app    # build and open the Mac app
make dmg    # a DMG to share
```

How the repo is organised and the rules every contributor (human or agent) follows: [`AGENTS.md`](AGENTS.md).

## License

[AGPL-3.0](LICENSE): use it, change it, share it; a changed version offered to others, online included, must publish its
code under the same licence. The Inter and Bricolage Grotesque fonts keep their own licence (OFL).
