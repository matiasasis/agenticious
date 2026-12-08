# Contributing to Agenticious

Thanks for helping out. Bug reports, ideas, and pull requests are all welcome.

## Reporting bugs and ideas

Open an [issue](https://github.com/matiasasis/agenticious/issues/new/choose) and pick a template.
For security problems, follow [SECURITY.md](SECURITY.md) instead.

## Building

You need macOS 14+ on Apple silicon and Xcode's command line tools.

```sh
script/run          # build and launch the app
swift test          # run the tests
```

The Stream Deck plugin lives in `streamdeck/` and has its own tests: `cd streamdeck && npm ci && npm test`.

## Pull requests

- Branch from `main` and open a pull request; `main` only accepts changes through pull requests.
- Keep each pull request to one change, and describe what it changes for the person using the app.
- If the change is visible to users, update `README.md` (including the feature list) and the download page in `docs/`.
- Add or update tests for behavior you change, and make sure `swift test` passes.
- Write UI text in plain language that someone who doesn't use git or a terminal can follow.
- Keep screenshots and UI captures outside the repository. Only app assets and reusable artwork belong in the source tree.

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
