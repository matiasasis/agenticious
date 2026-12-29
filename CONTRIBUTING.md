# Contributing to Agenticious

Thanks for helping out. Bug reports, ideas, and pull requests are all welcome.

## Reporting bugs and ideas

Open an [issue](https://github.com/matiasasis/agenticious/issues/new/choose) and pick a template.
For security problems, follow [SECURITY.md](SECURITY.md) instead.

## Building

Use macOS 14 or later on Apple silicon with Xcode and Swift 6.2 or later installed. To run an agent,
sign in to Claude Code or Codex and make it available in your login shell.

```sh
script/run          # build and launch the app
swift test          # run the tests
```

The [Stream Deck plugin](README.md#stream-deck) has its own tests. Run
`cd streamdeck && npm ci --ignore-scripts && npm test` with Node.js and npm installed.

## Pull requests

- Branch from `main` and open a pull request; `main` only accepts changes through pull requests.
- Keep each pull request to one change, and describe what it changes for the person using the app.
- For changes users can see, follow the [documentation checklist](#documentation-checklist).
- Add or update tests for behavior you change, and make sure `swift test` passes.
- Write UI text in plain language that someone who doesn't use git or a terminal can follow.
- Keep screenshots and UI captures outside the repository. Only app assets and reusable artwork belong in the source tree.

## Documentation checklist

Keep every feature discoverable in both the README and the site. Include the documentation in
the same PR as the feature, fix, rename or removal. Agents working in this repository follow
[update-agenticious-docs](.agents/skills/update-agenticious-docs/SKILL.md). You can also invoke
it with `$update-agenticious-docs` in Codex for a full audit.

GitHub Pages publishes `docs/` from `main` as soon as changes merge. The download buttons point
to the [latest published release](https://github.com/matiasasis/agenticious/releases/latest).

1. Update the [feature index](README.md#features), the relevant instructions in [README.md](README.md)
   and the [download page](docs/index.html). Link each site summary to the detailed guide.
   Label new behavior as unreleased until a published build includes it. Keep instructions for the
   current download when the same action has a different effect in the new version.
2. Check button names, shortcuts, defaults and Settings tabs against the app and its tests.
   Search for obsolete instructions. Update affected in-app help, presets, Stream Deck guidance,
   [issue forms](.github/ISSUE_TEMPLATE) and [security guidance](SECURITY.md).
3. Preview `docs/index.html` at desktop and mobile widths. Check links, downloads and README headings.
   Attach screenshots to the pull request for visible changes.
4. When [publishing a release](README.md#publishing-a-release), check the tag against the release
   notes and move the shipped features into the README feature list and the download page.

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
