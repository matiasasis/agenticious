---
name: update-agenticious-docs
description: Keep Agenticious documentation aligned with the Mac app and Stream Deck plugin. Use for feature additions, changes, removals, fixes that affect instructions, documentation audits, PR reviews and release preparation.
---

# Update Agenticious documentation

Work from the repository root. Start with the [documentation checklist](../../../CONTRIBUTING.md#documentation-checklist). For implementation work, make the documentation part of the same change. For review-only work, report gaps with the affected paths.

## Establish what ships

- Compare the branch with its actual base, including local edits. Check the affected views, commands, defaults and tests for what users see, what they can do and what happens next. Search for the old names and behavior throughout the guides.
- Check the latest published version and assets with `gh release view --repo matiasasis/agenticious --json tagName,assets`. Compare its tag with the target revision. GitHub Pages follows `main` immediately, while the download links follow the latest published release. Preserve current instructions and mark pending behavior **Unreleased**. If release status cannot be verified, keep the existing release claims and report the gap.
- For a full audit, walk the app by workflow. Check the menus, onboarding, Summon and workspace choices, presets, skills, shortcuts, Stream Deck, Activity, Conversation, Terminal, permissions, History, cleanup, provider checks, usage, notifications, appearance and updates. Look for new screens in `Sources/Agenticious/Views/`, commands in `AgenticiousApp.swift` and `LaunchOptions.swift`, bundled presets and plugin actions. Include features absent from this list.

## Update all affected surfaces

- In `README.md`, give each feature a discoverable entry and practical instructions. Check first steps, shortcuts, settings paths, troubleshooting and cross-links. Keep earlier release notes historical.
- In `docs/index.html`, cover each user-facing workflow in plain language and link to the relevant README section for details. Check installation steps, the illustration, version and download buttons. Keep the page easy to scan on a phone.
- Check `SECURITY.md` for permissions, trust, data handling and destructive actions. Check `CONTRIBUTING.md`, the PR template, issue forms, in-app help, preset guidance and plugin instructions for affected steps. Edit only surfaces that need a change.
- When preparing a release, follow [Publishing a release](../../../README.md#publishing-a-release). Reconcile the complete tag range with the release notes, README, site, bug report version and app and plugin versions. Promote only features included in the build. Documentation work alone never authorizes merging or publishing.

## Verify

Check README anchors and file links, cross-page links, local assets and the app and plugin download targets. Preview the site at desktop and phone widths and exercise the changed links. Keep screenshots outside the repository and attach them to the PR for visible changes. Follow the repository test checklist. Report what you verified and any remaining gaps. After an authorized publication, check the live page and downloads.
