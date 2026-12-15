# Agenticious


## Download

Download the Apple silicon build from [GitHub Releases](https://github.com/matiasasis/agenticious/releases).
Requires macOS 14+ and Claude Code or Codex installed and authenticated.
Unzip the download and move Agenticious.app to Applications.
For a Stream Deck, download `Agenticious.streamDeckPlugin` from the same release and open it (see **Stream Deck** below).

The app uses free ad-hoc signing; it has no Apple Developer ID signature or notarization.
If macOS blocks the first launch and you trust the download, try opening it once, then go to
**System Settings → Privacy & Security → Open Anyway** and confirm.
See [Apple's instructions](https://support.apple.com/en-us/102445). Organization policies may prevent this override.

### What's new in 1.6.0

- **Replies stay with each conversation.** The floating reply box keeps your draft and attachments when you switch
  agents. Attach a file with **+**, paste a screenshot with **⌘V**, or hover over the ring to check context usage.
- **Review new cleanup commands** on the agent’s page before they run. Commands saved before this update keep their
  previous behavior. File links in replies reveal files in Finder.
- **Progress catches up after a restart.** Agents retry reports over a private connection and flag delivery problems
  on their cards. Opening Agenticious again brings the running copy forward.
- **New Codex models stay available** when an older Codex rewrites the shared list. Agenticious checks the installed
  version’s list when it checks for updates.
- Codex sessions show **Needs you** when the folder access prompt offers **Back to Agent Command Center**.
- **Mark as finished** now sits on the right of each sidebar card.
- If the saved agent list is damaged, Agenticious sets it aside so you can keep working.

### What's new in 1.5.1

- **Agents always reach the app**: if Agenticious can't listen for its agents (for example while another copy of
  the app is still closing), the Control Room shows a warning and the app keeps trying until it can. Before, plans
  and finished turns were silently lost, so cards could stay on "Waiting for plan…" after the agent had replied.
- A Codex agent that has finished its turn now shows **Your turn**, even if its finished notice never arrived.

### What's new in 1.5.0

- **Ongoing sessions** let you keep working with the same agent until you end the session.
  Edit Chat, Iterate or Prototype in **Settings → Task presets**, or choose **Ongoing** for any preset.
- **Continue a completed task** in the same conversation before marking it as finished.
- **Reply composer**: attach local files with **+**, paste screenshots with **⌘V**, and see how much context the agent has used.
- **Shortcuts for any setup**: **Settings → Shortcuts** gives a key combination a project, a preset, an agent, a
  model and thinking effort. Each project remembers its last preset.
- **Settings → Updates** checks Agenticious, Claude Code, Codex and Oh My Zsh (when your shell loads it).
  The globe in the top right shows how many updates are available.
- **Background checks** run every 6 hours. When a tool has an update, a sidebar card offers **Update** and **Later**.
  The notification opens **Settings → Updates**.
- **Models your Codex can't run yet**: when Codex refuses a model, Activity says so instead of only the terminal, with
  **Update** for Codex. The Summon window warns first when the model list came from a newer Codex than yours (another
  app, such as an editor, can refresh it).

### What's new in 1.4.1

- **Settings**: the button at the bottom of the sidebar is now called **Settings**, and **Updates** has a tab of its
  own beside **Task presets**, **Skills** and **Preferences**.
- **Icons for Swift packages**: a Swift package project shows the app icon kept with its code, such as
  `BundleIcon.png` or `AppIcon.png`.

### What's new in 1.4.0

- **Create a workspace**: the button beside **Workspaces** opens a folder you already have or creates a new one for a
  topic, with its own name, place and icon. With **Remember what agents learn (recommended)** on, agents there read the
  notes earlier agents kept before they start and keep them up to date, so the next conversation starts with the context.
- **A simpler Summon window**: a little bigger, and titled with the project, as in **Summon an agent for my-app**.
  Agent, model and **Thinking effort** share one row; **Own worktree** and **Skills**, now marked optional, sit side by
  side; **Task input** fills the room that's left, and **Recent** shows four inputs of up to two lines.
- **Always the newest model**: each model family is offered at its newest version, with the version shown
  (**Opus 5.5**, **Sol 6.2**), for Claude Code and Codex alike. **Use a different version…** lists every version.
- **New models, announced**: when Claude Code or Codex adds a model, a pop-up says so, with **Use it** to summon an
  agent on it, and the model is marked **NEW** in the model list.
- **Project icons**: projects show their own icon (a favicon, app icon or logo, the most recently changed one) and the
  repository's owner. Projects without one, and **No project**, show a matching tile.
- **A tidier sidebar**: larger project names, a **+ Agent** button on each project with an easier-to-read tooltip, and
  shorter agent cards.

### What's new in 1.3.1

- On macOS 27, buttons in the sidebar work again. **Summon agent**, **History** and **Customize** used to respond
  only when you clicked well below them.
- **Chat** is built in again: always offered after Custom task, the conversation goes on until you end it.
  It's no longer one of the editable presets.
- A simpler app icon: the same face in flat colours, with much less detail.
- While the agent works, Activity says **Thinking…**.
- Recent inputs in the Summon sheet are smaller and gray, so they stay in the background.

### What's new in 1.2.0

- Check for app updates in Preferences, download them in the background, and choose when to restart.
- Mark all Done agents as finished from the sidebar. Each agent runs its archive cleanup.
- Summon remembers recent task inputs separately for each project and preset.

### What's new in 1.1.1

- **Preferences** keeps to the left in a wide window, with a new **Appearance** section for text size and the
  sidebar's branch names.
- **Back to queue** in Customize returns to the agent overview.
- The Claude and Codex usage badges in the top bar share one height, and the sidebar shows the Agenticious name
  without the logo.
- At larger text sizes in a short window, Customize and an agent's reply field stay in view; a tall plan scrolls
  on its own.

### What's new in 1.1.0

- **Permission requests in Activity**: Allow or Deny what Claude asks to run from a card, with a **Permission required** status.
- **Agents that never start**: a missing CLI or a failed launch shows **Didn't start** with what the terminal said, and
  a shell start-up waiting for you (an update prompt, a password) shows as **Needs you**. **Try again** relaunches.
- **Recent task inputs**: the Summon sheet offers the selected project's recent inputs for each preset, ready to use again.
- **Summon from anywhere**: give a preset a system-wide shortcut; choose whether its floating window opens on the main
  display, the current display, or over the current window.
- **Stream Deck plugin**: every preset behind one key, now a download of its own.
- **Text size**: scale the whole app, terminal included, up to 150%.

## Publishing a release

Run `script/release` on an Apple silicon Mac with Xcode installed. It builds an optimized app,
verifies its ad-hoc signature, builds and tests the Stream Deck plugin (it needs Node.js and npm), and writes
`Agenticious-macOS-arm64.zip`, `Agenticious.streamDeckPlugin`, `appcast.xml` and `SHA256SUMS.txt` to `.build/release/`.
Set the version in `Resources/Info.plist` and `streamdeck/build.js` first, and increment `CFBundleVersion` so installed copies recognize the update. Feed generation uses the Sparkle signing key under the `agenticious` account in the login Keychain. Upload all four files to the versioned GitHub Release. No Apple Developer membership is required.
The static download website is in `docs/`; configure GitHub Pages to serve that directory.

A native macOS dashboard for running many coding agents (Claude Code and Codex) at once without juggling terminal windows.

- **Your agents, your pick**: a welcome guide on first launch finds which of `claude` and `codex` your login shell can
  run. Agenticious then offers, checks and tracks usage only for the agents you use.
- **One card per agent**. Open a card to see a two-line task preview. Choose **Show more** to read the full
  description or **Show less** to collapse it.
- **Customizable task cards** let you choose Regular or Compact and pick the details to show separately on Home and in the sidebar.
- **Auto-finalize** can move completed tasks to History and run cleanup automatically. Turn it on per Task preset.
- **Session mode** lets you choose between a task the agent finishes and an ongoing conversation you end yourself.
- **Chunk boxes** show the steps and progress of agents in Task mode.
- **"Needs you" and "Permission required" float to the top** with the reason. You also get a dock badge, a sound and a menu-bar counter.
- **Approve in place**: when Claude asks to run a command or change a file, the request is pinned at the top of
  Activity with **Allow** and **Deny**. Its own menu stays usable in the terminal.
- **Follow up on a Done task** with **Continue**. The reply box opens in Activity.
  **Send** gives the agent your next message. **Cancel** keeps your draft and leaves the task complete.
  To archive the task, choose **Mark as finished** on the right of its sidebar card.
- **Images in replies**: paste a screenshot or copied image into Activity, then send it on its own or with a question.
- **Software updates** for Agenticious, Claude Code, Codex and Oh My Zsh appear in Settings → Updates. The globe shows how many updates are available.
- **The real terminal** is one click away. Each agent runs in an embedded terminal (SwiftTerm) that keeps running when you close its window.
- **Usage**: session and weekly limits for each agent you use. Codex's come from its session logs. Claude's come from the status line
  of agents started here (until one has replied, you see an estimate of today's tokens instead). Usage and provider
  checks only run while Agenticious is the active app, at intervals set in **Settings → Preferences → Background refresh**.
- **Hide unused presets** in **Settings → Task presets** to keep Summon and Stream Deck tidy. Show them again any time.
- **Summon from anywhere**: bind a key combination to a project, preset and agent configuration, or put your visible presets behind one Stream Deck key,
  and a floating Summon window opens over whatever you are working on. Click the project name in the title to see
  a compact list of favorites with the parent folder under each name. Each project remembers its last preset.
- **Project icons and owners**: projects that have an icon of their own (favicon, app icon, logo) show it beside their
  name, and the sidebar shows who owns each repository.
- **Workspaces that remember**: create a workspace for a topic, with its own icon, and agents keep notes there that
  the next agent reads first, so you don't explain the topic twice.
- **New models, announced**: when Claude Code or Codex adds a model, a pop-up tells you, and the model is marked
  **NEW** in the Summon window until you've looked.
- **Recent inputs**: each task preset remembers what you started it with in each project, and the Summon sheet offers the last four
  to use again.
- **Text size**: scale all of the app's text, the terminal included, from 100% to 150%.
- **Start-up problems in plain sight**: if your shell's start-up stops to ask something, or the CLI can't start,
  the agent says so with what the terminal shows, instead of sitting at Starting.

## Run

```sh
script/run
```

`script/run` builds a signed local `.build/Agenticious.app` bundle, required for macOS notifications.
After updating, quit the previous app when its agents are no longer running, then run the script again.
In **Settings → Preferences → Notifications**, enable macOS notifications and accept the system permission prompt.
Notifications open the relevant agent; sounds and notifications can be toggled separately. Existing
settings from the bare executable are imported on first bundled launch.

Requires macOS 14+ and the `claude` / `codex` CLIs on your login shell's PATH. If it can't start from there, the agent says why.

## How it knows what the agent is doing

```
agent ──hooks / notify──┐
                        ├──► POST /hook/<session>/<event> on ~/Library/Application Support/Agenticious/events.sock ──► Agenticious
agent ──agenticious MCP───┘
```

Agents report on a Unix socket in your own Library folder, so only your user can send reports or pose as the app
(and a web page can't reach it at all). Port 47821 serves only the Stream Deck plugin and turns hook requests away.
Hooks call `/usr/bin/curl` with `--noproxy '*'`, so a proxy set in your shell doesn't catch them, and retry for a few
seconds if the app is briefly unavailable. The MCP bridge retries too, then keeps undelivered calls in
`~/Library/Application Support/Agenticious/outbox/` and sends them, in order, once the app is back.

| Signal | Claude Code | Codex |
|---|---|---|
| Chunk plan | `agenticious` MCP tools (`set_plan`, `update_chunk`); falls back to mirroring its TodoWrite list | `agenticious` MCP tools |
| Needs you | `Notification` hook (other prompts / idle), `need_human` tool | `need_human` tool |
| Permission required | `PermissionRequest` hook, held open while its card shows in Activity; `Notification` hook (`permission_prompt`) when only the terminal can answer | — |
| Tool finished | `PostToolUse` / `PostToolUseFailure` hooks, which also end a permission wait | — |
| Turn finished | `Stop` hook; background tasks or scheduled wakeups show as Waiting | `notify` (agent-turn-complete), or the turn's end in its session log when that notice is lost |
| Plan limits | `statusLine` command (`rate_limits`) | session logs |
| Done (Task mode) | `finish` tool | `finish` tool |
| Cleanup on end | `add_cleanup` tool | `add_cleanup` tool |
| Subagents | `SubagentStart` / `SubagentStop` hooks and tool hooks carrying `agent_id` | — |
| Start-up | Until the login shell runs the CLI: its process, terminal mode and screen (waiting for an answer, or ended before the CLI started). Then the folder-trust, sign-in and update screens | same |

**Self-healing.** If Agenticious can't listen for its agents, the sidebar shows a warning on every screen, a
notification says so once, and the app keeps retrying every 2 seconds until it can. The socket is checked again (one
`stat`) before every agent launch and whenever the app comes forward, and made again if something deleted it. Opening
the app a second time brings the running copy forward instead. Reports for an agent this app doesn't run get a 404, so
nothing counts them as delivered. A Codex agent's log is watched for the end of its turn (one `stat` every 2 seconds,
then only the log's last 64 KB), so a lost notice can't leave it on Working. A Claude agent that runs tools for 45
seconds without a single report reaching the app says "Agenticious can't hear from this agent" on its card. The list
of agents upgrades its storage in one step at a time, so an interrupted upgrade can run again, and a damaged file is
kept aside as `agenticious.sqlite.damaged-<date>` and replaced.

The built-in "skill" is `Sources/Agenticious/ChunkingPrompt.swift`. Claude gets it through `--append-system-prompt`. Codex gets it prepended to the task.

Nothing in your global config changes. Per-session Claude settings and MCP config are written to
`~/Library/Application Support/Agenticious/sessions/<id>/` and passed with `--settings` / `--mcp-config`. Codex uses `-c` overrides.
Note: those Codex overrides replace your own `notify` setting for sessions started from Agenticious, and the Claude
settings replace your own `statusLine` there (it shows the model and both limits instead).

### When an agent doesn't start

Agents start in your login shell (`zsh -lic`), so they get your PATH. In agent terminals Agenticious skips Oh My Zsh's
update question and its tmux autostart (unless `ZSH_TMUX_AUTOSTART_ONCE=false`), by setting `DISABLE_AUTO_UPDATE` and `ZSH_TMUX_AUTOSTARTED` for start-up only.
The command unsets them before the CLI runs, and your own terminals are unaffected. A `zstyle ':omz:update' mode` in
your .zshrc still wins.

If start-up stops to ask something (an update question, a passphrase, a password), the agent shows **Needs you** with
the question as the terminal shows it; answer it in the terminal. If Claude Code or Codex can't start, the agent shows
**Didn't start** with the terminal's last lines, the exit code, and the likely cause and fix when it is recognised (for
example a nodenv Node version without the CLI). **Try again** starts it again once fixed. Agenticious never answers for
you and never switches to another copy of the CLI on its own.

A start-up file that leaves the cursor after text ending in a colon, question mark or bracket and then works quietly for
a while can show as **Needs you** until it moves on.

## Layout

| Path | What |
|---|---|
| `Sources/Agenticious/AgentLauncher.swift` | Builds the command line, hooks and MCP config per agent |
| `Sources/Agenticious/EventServer.swift` | Loopback HTTP listener; keeps a hook's connection open until it is answered |
| `Sources/Agenticious/EventInterpreter.swift` | Event → status / chunks |
| `Sources/Agenticious/AgentPermission.swift` | Permission requests: what a card shows, the hook replies, and when a held request is answered or handed back |
| `Sources/Agenticious/Views/PermissionCard.swift` | The permission card pinned at the top of Activity |
| `Sources/Agenticious/SessionStore.swift` | Running sessions, terminal processes, dock badge |
| `Sources/Agenticious/ShellStartup.swift` | How far an agent's login shell got, and whether it waits for you |
| `Sources/Agenticious/ProcessExitWatch.swift` | Notices an agent's process ending |
| `Sources/Agenticious/UsageMonitor.swift` | Codex and Claude plan limits |
| `Sources/Agenticious/ModelCatalog.swift` | The model families, versions and thinking efforts the Summon window offers for each agent |
| `Sources/Agenticious/ProjectDetails.swift` | Finds a project's own icon (the most recently changed favicon, touch icon, app icon or logo) and its repository owner |
| `Sources/Agenticious/NewWorkspace.swift` | Creates a workspace folder with its icon and the notes agents keep there; adds finished tasks to its history |
| `Sources/Agenticious/Views/AddWorkspaceSheet.swift` | Add workspace: open a folder or create a new one |
| `Sources/Agenticious/ModelNews.swift` | Notices models an agent has just added, announces them and marks them **New** |
| `Sources/Agenticious/AgentClients.swift` | Which coding agents you use, and which CLIs the login shell finds |
| `Sources/Agenticious/Views/OnboardingSheet.swift` | The first-launch welcome guide |
| `Sources/Agenticious/HotkeyCenter.swift` | System-wide shortcuts (Carbon hot keys, no Accessibility permission) |
| `Sources/Agenticious/SummonPanelController.swift` | The floating Summon window a shortcut opens over other apps |
| `Sources/Agenticious/PromptHistory.swift` | The task inputs remembered per preset for the Summon sheet's **Recent** row |
| `Sources/Agenticious/StreamDeck.swift` | What the Stream Deck plugin asks the app: the presets with their key images, and a Summon window |
| `streamdeck/` | The Stream Deck plugin (JavaScript on Node.js) |
| `Sources/agenticious-mcp/main.swift` | Stdio MCP server the agents call |

## Worktrees

For a git project, the New Agent sheet can run the agent in its own worktree, so parallel agents don't edit the
same checkout. Agenticious creates `<repo>/.claude/worktrees/<task-slug>` on a new `agenticious/<task-slug>` branch
from the current `HEAD`. It adds that folder to `.git/info/exclude` (local only, nothing committed), so it stays
out of `git status`. Because the folder sits inside the repo, Claude doesn't ask to trust each new worktree.

**Delete worktree** (right-click the agent) is enabled once the agent has exited. Git refuses if the worktree has
uncommitted changes, and the branch is always kept.

## Task presets and skills

A task preset is a mission you run often, saved once. Pick it at the top of the Summon sheet, type the task input
(a ticket, a PR link, a few words), and the agent starts with the preset's prompt, your input in place of `{{input}}`,
and the preset's skills. Skills are optional in the Summon sheet: without any, Claude Code and Codex still use their
own installed skills, and the project's, when they fit the task. **How presets work** at the top of **Task presets** walks through the same steps.

Open **Settings → Task presets** at the bottom of the sidebar (or press `⌘,`) to create, edit, or delete task presets. Each preset has a name,
description, session mode, title, prompt, and optional skills. Use `{{input}}` in the title or prompt for the task's
input. Every task uses one required text area for the request and context. Selected skill references are appended automatically. The Custom task is editable and always
remains available. Changes affect new tasks. Existing conversations keep their original prompts and modes.

Choose **Hide** on a preset's card to remove it from Summon and Stream Deck. The card stays in Settings with
its prompt, skills, recent inputs and position intact. Choose **Show** to bring it back. If a project's last
preset is hidden, Summon opens on Custom task. A keyboard shortcut set to a specific preset still opens it.

**Auto-finalize** is off by default. In **Task** mode, turn it on to run **Mark as finished** automatically
when the agent ends its reply with the task **Done**. This moves the task to History, stops the agent and runs
the usual cleanup, which can remove its worktree. Leave it off if you want time to review the result or ask
follow-up questions. Ongoing sessions always wait for you to end them.

Presets are saved per user in `~/Library/Application Support/Agenticious/task-presets.json`. A damaged saved
file is preserved and reported instead of silently overwritten. On first launch, the bundled `task-presets.json`
seeds this file. When you upgrade from a version without session modes, Agenticious adds missing Chat, Iterate and
Prototype starters after Custom task. It keeps your prompts, shortcuts and relative order. Older Chat sessions and
presets use Ongoing mode. Other older presets use Task mode. The next save records each preset's `sessionMode`
(`task` or `ongoing`). You can edit, reorder or delete any of the three starters. Deleted presets stay deleted.

**Recent inputs.** Summon remembers inputs for each project and preset. **No project** has its own history. Under **Task input**,
the Summon sheet and floating window show the last four inputs for that selection, newest first, with up to
two lines of each and how long ago it was used. Click one to put it in **Task input** in place of what is there;
**⌘Z** brings back what you had typed. Hover a box and click **×**, or right-click it and choose **Remove from recent**,
to forget it. Switching projects or presets switches the row. An input is remembered when an agent or
chat starts with it. The app trims whitespace and skips images. Reusing an input moves it to the front.
The app keeps 20 inputs per project and preset in `~/Library/Application Support/Agenticious/project-prompt-history.json`.
Deleting a preset drops its history across projects. Inputs stay on this Mac. A missing or damaged file leaves the row empty.
Older versions saved inputs without project information, so project histories start empty after upgrading.

**Shortcuts.** Open **Settings → Shortcuts → New shortcut**. Click **Record shortcut** and press the keys together,
for example `⌃⌥R`. Include ⌘, ⌃ or ⌥ unless you use a function key. Esc cancels recording. Standard shortcuts
such as ⌘V, ⌘S and ⌘Q stay available to other apps.

Choose a favorite project, **No project** or **Last project**. Pick a preset (including Chat) or use the project's
last preset. Keep the last agent settings or choose Claude Code or Codex, a model and thinking effort. Worktree
choices apply to all presets in Git projects. For example, one shortcut can open Review PR in your app with Opus
at high effort and another can open Review PR in your website with Codex. Each key combination works system-wide
and must be unique.

Press the keys in any app while Agenticious is running. The floating Summon window opens with your choices.
You can change them before starting. Press another shortcut to switch the setup while keeping the text and
images in the window. **Start agent** (⌘ Return), **Cancel** or Esc closes the window. When working in another
app, the agent starts in the background. From Agenticious, the main window turns to the new agent.
**Settings → Preferences → General → Summon window opens** controls where the window appears.
Shortcuts need no Accessibility permission.

Existing preset shortcuts move automatically to `~/Library/Application Support/Agenticious/shortcuts.json`
and keep using the last project. Edit or remove them in **Settings → Shortcuts**. The list flags unavailable
projects, presets, disabled agents and keys macOS refuses. If another app already uses a key combination,
you may need to choose a different one.

**Stream Deck.** The plugin in `streamdeck/` puts every visible preset on a 15-key Stream Deck behind one key. The
**Agenticious** key (the app's icon) opens a page with **Back** at the top left and a key for each preset, in the
order you arranged them, so a preset keeps its place whichever you use most. Each key is drawn by the app like the
preset's card: its name above its symbol. Pressing one opens the floating Summon window on that preset, exactly as
its shortcut would, and returns the deck to the profile it was showing; presets need no shortcut for this. Past 14
presets the last key becomes **More**. The page follows preset edits within a couple of seconds, and says
**not running** when Agenticious is closed or older than the plugin.

To install it, download `Agenticious.streamDeckPlugin` from
[GitHub Releases](https://github.com/matiasasis/agenticious/releases) and open it; Stream Deck asks to install it.
Then drag **Agenticious** from the action list onto a key. To build it from source instead:

```sh
cd streamdeck
npm ci --ignore-scripts
npm test
node build.js   # dist/com.mati.agenticious.sdPlugin
```

Quit Stream Deck, copy `dist/com.mati.agenticious.sdPlugin` into
`~/Library/Application Support/com.elgato.StreamDeck/Plugins/`, and start Stream Deck again. The first press installs the bundled page. The plugin talks to the app's loopback
port (`GET /presets`, `POST /summon/<preset-id>` on 47821, or `AGENTICIOUS_PORT`); the app ignores those requests
when a browser sends them for a web page. It needs Stream Deck 6.5 or later.

**Settings → Skills** browses `SKILL.md` files from personal `.agents/skills`, `.codex/skills` (respecting `CODEX_HOME`),
`.claude/skills`, `/etc/codex/skills`, project skill folders up to the repository root, and Codex/Claude plugin
caches. Add other locations with **Search folders**. Symlinked folders are followed and identical files are
shown once. Cached plugins are labeled as such: a cached skill does not mean its plugin or tools are enabled.

Select a skill to inspect its instructions or reveal its file. Create personal or project skills for Codex or
Claude Code, and edit personal/project skill files in the app. Plugin-cache and system skills are read-only.
Edits preserve the complete Markdown file and reject a save if another editor changed it in the meantime.

Use **Choose skills** in a task or preset to attach skills. Agenticious asks the agent to read the selected
absolute paths and resolve supporting resources from their skill folders. Missing or unreadable selected files
prevent launch with an error; attaching a skill does not install its tools or enable its plugin.

For UI inspection, `--settings`, `--skills`, `--preferences`, `--updates`, `--onboarding` (the welcome guide), `--new-agent [preset-id]`, and `--summon-panel [preset-id]` (the
floating window, saved as `Summon agent.png`) can be combined with `--snapshot-dir /tmp/agenticious-shots`. Run configuration and skill tests with `swift test`.

## Next steps

- Persist sessions across app restarts (`claude --resume`, `codex resume`)
- System notifications (needs a proper `.app` bundle)
- Codex approval prompts don't trigger a hook yet, so they only show up if the agent calls `need_human`

### Navigation and menu bar

When a task shows **Done**, choose **Continue** on its card or at the bottom of the task to ask a follow-up.
If the agent has stopped, Agenticious reopens the saved conversation when its ID and working folder are still available.
The original task stays complete until you send a message.

The sidebar shows active agents grouped by workspace. **History** below the workspace list opens archived agents, newest first, with 20 results per page. Search by task, workspace, branch, or provider; opening an agent and returning to History preserves your search and page. Tasks stay in **Queue** unless you archive them or enable **Auto-finalize** for their preset before launch. Use **Mark as finished** at the bottom of an agent view to stop it, clean up its resources, and move its history to **History**. **Move to Queue** restores the saved task to the list; it does not recreate a removed worktree. Resume is available only while its working directory still exists. Existing completed tasks return to Queue when upgrading to this manual behavior. Each card uses its status color for its background tint and border, with a stronger border for the selected sidebar card. Select a card to return to its terminal, or right-click for session actions. Use the folder button beside **Workspaces** to add a workspace: **Open a folder** adds one you already have, and **Create a new one** makes a fresh folder for a topic (see **Workspaces that remember** below).

In **Settings → Preferences → Appearance → Task cards**, choose **Sidebar** or **Home**, then **Regular** or
**Compact**. Each size remembers its own settings for that view. You can hide the progress bar and keep the
step count, show the worktree folder alongside the branch, or keep just the task and status dot. Questions
and errors stay visible. Hiding sidebar action buttons leaves the controls in the agent view available.

The top bar shows Codex model-specific quota availability (such as **GPT-6 Astra: Available** or **Limit reached**) separately from its account percentages. Provider limits stay side by side, in badges of one height, while there is room, hiding the Control Room label before stacking in a narrow window. Summon agents with **+ Agent** beside each workspace, with **⌘N**, or from any app with a preset's shortcut. The live usage response reports availability and an optional reset time rather than a percentage. It refreshes at the usage-check interval in Preferences using your existing Codex sign-in. If a refresh fails, the last result is explicitly labeled as last reported; account percentages continue to come from local logs.

Below the Agenticious name at the top of the sidebar, **Agents** counts tasks outside history, **Working** counts starting or actively working agents, and **Needs you** counts agents blocked on your input or approval, including those showing **Permission required**. Waiting and idle processes do not count as working.

**Settings → Updates** checks Agenticious through Sparkle and the enabled coding agents through their release feeds. The globe in the top right shows the number of updates available and opens a shortcut to the list. Provider checks use the login shell for the last Summon workspace. Choose **Update** to run the provider’s updater or Homebrew for a cask, then Agenticious checks the installed version again. Provider updates take effect for new processes.

Agenticious starts agents in zsh. If your login shell loads Oh My Zsh in your home folder, **Settings → Updates** also
shows its installed and available revisions. **Update** runs Oh My Zsh’s own updater and verifies the result. New shells
use the update. Agenticious doesn’t install Oh My Zsh or change your shell settings.

With **Check for updates automatically** on, Agenticious checks Claude Code, Codex and Oh My Zsh at launch and every
6 hours, even in the background. For each new version, a sidebar card offers **Update** and **Later**. If notifications
are on, you also get one notification per version that opens **Settings → Updates**. Agenticious waits for you to choose
**Update** before updating these tools. **Later** hides the card until a newer version comes out. You can also choose
**Later** for coding agents in Summon. Settings → Updates and the globe still list the update.

Codex's model list is shared with any other app that runs Codex, and it records which Codex version fetched it. When that
version is newer than the Codex your agents run, picking a model other than **Default** in Summon says the model may need
the newer Codex, with **Update** and no **Later**: OpenAI refuses new models to older Codex versions, with a message about
ChatGPT accounts. When the list is older than your Codex instead (a session still running an older Codex in another
app rewrote it), Agenticious asks your Codex for its own list with `codex debug models` when it checks for updates, keeps
it in `~/Library/Application Support/Agenticious/codex-models.json`, and shows whichever list came from the newer Codex.
When Codex ends a turn on an error, Activity shows it as **Codex stopped**; for a refused model it adds a
note with **Update**, or says Codex is already up to date, so you can resume the agent or summon a new one. The background download and restart options apply to Agenticious itself.

**Settings** keeps task presets, skills, preferences and updates together while the agent sidebar stays visible; **Back to queue** returns to the agent overview. Preferences are split into sections: **General** (default worktree behavior, where the Summon window opens), **Coding agents** (which agents you use), **Appearance** (text size and task cards), **Notifications**, and **Background refresh** (how often provider connections, usage limits and new models are checked). **Updates** shows the version you have, with **Check for Updates…** and whether updates are checked for, downloaded in the background, and installed once no agent is working. The macOS menu bar shows a monochrome “A” with a spark, with a count only when agents need your attention.

Every agent has an **Archive** button beside its status and step count, plus an archive action in its right-click menu. Archiving stops its process, descendants, and owned terminal process group (escalating to kill if needed), releases the terminal, removes its per-session launch configuration, and attempts to remove its worktree. Known leftover provider processes are identified by this session's exact launch markers after a restart. **Mark as finished** uses the same cleanup. History and Git branches are preserved; worktrees with uncommitted changes or another queued agent are kept, with a warning. The main checkout and shared scratch folder are never removed. Archived activity is read once without background polling. Use the Archive button or **Retry archive cleanup** to retry worktree cleanup on older finished tasks.

### Text size

**Settings → Preferences → Appearance → Text size** scales the app's text from 100% to 150% in steps of 10%, and applies as you choose: the main window with its sheets and popovers, the menu bar panel, the floating Summon window, reply boxes, and the embedded terminal, which reflows to the new size. **View → Make Text Bigger** (**⌘+**, or **⌘=** without Shift), **Make Text Smaller** (**⌘−**), and **Actual Size** (**⌘0**) do the same from the keyboard while the main window is in front. Symbols set in text grow with it, and a box that holds text grows where the text would otherwise be cut off; spacing, corner radii, and decorative sizes stay as they are. Menus, alerts, tooltips, segmented controls, and the menu bar itself are drawn by macOS and keep the system's size.

macOS apps do not follow a system-wide text size on their own, so this is the app's own setting. It is stored as `textScale`: launching with `-textScale 1.3` tries a size for one run without saving it; choosing a size in the app during that run takes over from the argument and is saved.

### Coding agents and the welcome guide

The first time Agenticious opens, a welcome guide asks which coding agents you use. It looks for `claude` and
`codex` in your interactive login shell (aliases count) and starts with the ones it finds; for one it can't find it
shows the `npm install -g` command, and for one it finds, the command to sign in. It then lets you add a project
folder, choose whether new agents get their own worktree, and show or hide each starter preset. **Skip for now**
closes it and keeps your agent and preset choices as they were.

Change the choice later in **Settings → Preferences → Coding agents**, where **Show welcome guide** opens the guide
again. The Summon sheet, the Providers page and button, provider checks, and the usage limits in the top bar and menu bar show only
the agents turned on there; at least one stays on. Until you choose, both are on, as before.

### Provider diagnostics

Open the connection-status button beside the usage meters, then **Manage providers**, to check Claude Code and Codex account access and MCP status in your home folder or a selected project. The toolbar warning icon opens a compact provider summary. Checks run while Agenticious is the active app, at the interval set in **Preferences → Background refresh** (every 6 hours by default); **Refresh** and changing the folder run a fresh check. Authentication and connection failures include recovery instructions.

Claude checks MCP connections; Codex reports configured authentication without claiming the server is reachable. Session-only MCP overrides and worktree configuration can differ from these folder checks. Raw command output, server URLs, and credentials are not shown. Run the displayed provider commands in that folder for full details, then refresh after fixing an issue.

### Pull request links

Agent details show saved PR links above the step cards. Full HTTPS PR URLs in task text, Claude tool results, progress notes, and completion summaries are captured automatically. Agents use `set_pull_requests` to attach verified links as soon as they identify or create a PR, including every PR in a stack. Bare numbers must first be resolved against the actual repository by the agent. Links are deduplicated and kept across app restarts, including in Finished sessions. Existing sessions can report links in progress notes even without the new MCP tool.

Step cards use equal heights; hover a card to read its complete title and note.

### Activity and terminal

Agent details default to **Activity**, a structured view of provider messages and tool calls. Command/input blocks include copy controls and working-directory context; long inputs and output can be expanded, errors open automatically, and unknown result statuses remain neutral. Markdown emphasis, links, and fenced code blocks render separately. Only web (`http`, `https`) and email links are clickable; a file the agent names opens its folder in Finder with the file selected, so a script can't run from a click. Use **Terminal** or **Respond in terminal** for replies, approvals, interactive prompts, and raw output. Switching tabs keeps the agent process alive.

When Claude asks with its question tool, the question appears pinned at the top of Activity: each question with its options (single or multiple choice) and an **Other** field. **Send answers** returns them to Claude through a held `PreToolUse` hook, so Claude continues without showing its menu. **Answer in terminal instead** releases the hook and Claude's own menu appears. A held question waits up to a day before falling back to the terminal. When the agent finishes its turn or asks with `need_human`, a reply box at the bottom of Activity types your reply into its prompt. Press **Return** to send or **Shift + Return** for a new line. Use **+** to attach files by local path, or paste images with **⌘V**. Remove any attachment before sending. Hover over the context ring to see the percentage used. A question mark means the agent hasn’t reported a reading. If a card appears, the box returns with your draft text and images after you answer it. Claude's permission requests get a card of their own (see **Permission requests** below); startup prompts are still answered in the terminal.

Activity reads the session's local Claude or Codex JSONL log every two seconds while visible. Claude sessions are matched by conversation ID. Codex uses its reported conversation ID or a unique marker added to new Agenticious prompts, never just the workspace folder. Older Codex sessions without a known ID may need to finish a turn before activity becomes available. Private reasoning records are not displayed. Provider log formats may change; when a log is unavailable, use the terminal.

The view reads up to the latest 4 MiB, shows at most 200 entries, and labels content truncated beyond 32 KiB per field. Activity history comes from the provider's log, so disabling or deleting those logs also removes that history from this view. No additional transcript copy is saved by Agenticious.

**+ Agent** opens the selected workspace with its last preset. **No project** has its own choice too.
**⌘N** uses the selected agent's project or the last workspace. Click the project name in the title to
switch workspaces and restore that project's preset. An explicit preset from a shortcut or `--new-agent`
takes priority. Model and thinking effort are remembered separately for each provider.
**Task input** grows to take whatever room is left at the bottom of the window, and gives it back when an image or a larger text size needs it. Removed favorites are not restored as the default workspace. The sheet adapts to the available display size (up to 1080 × 920 points). Provider, **Model** and **Thinking effort** share one row, the last two as drop-downs; a model without a choice of effort shows **Not adjustable**. Below them, **Own worktree** (all presets in Git projects) and **Skills** sit side by side, and Skills takes the whole row when there's no worktree to offer.

**Project icons and owners.** Agenticious looks in each project folder once per launch, in the background. It reads only the usual icon folders: the top of the repository, `public/`, `static/`, `assets/`, `app/`, `src/app/`, `app/assets/images/` (and its `logos/` and `icons/`), `build/`, `src-tauri/icons/`, `.github/` and a few more (the full list is `ProjectDetails.folders`). For Swift packages it also checks each immediate target’s `Sources/<target>/Resources/` folder for icons such as `BundleIcon.png` and `AppIcon.png`. There it collects touch icons and app icons (`apple-touch-icon*.png`, `icon.png`), favicons (`favicon.ico`, `favicon-32x32.png`) and logos (`logo.png`). The one changed most recently wins, dated by its last git commit (or the file's date outside git), so an old icon left behind after a rebrand loses to the new one. Between equally recent files, an app icon beats a favicon, and a favicon beats a logo. A file that doesn't open as an image is skipped. A project without one shows a folder on a plain tile, so names still line up; **No project** shows a light bulb, with **Ideas & questions** above it and a line setting it apart from the folders. The sidebar also shows the repository's owner as a small label above the project name: the account or organization in the `origin` remote's address (`git@github.com:acme/app.git` → acme). A project without a remote shows none.

**Workspaces that remember.** **Create a new one** in Add workspace makes the folder (by default in `~/Agenticious`; **Change…** picks another place, and the choice is remembered) and saves its icon as `.agenticious/icon.png`. The sidebar shows it ahead of any other image in the folder, so a logo an agent saves there later doesn't replace it. With **Remember what agents learn (recommended)** on, it also writes:

- `AGENTS.md`: the workspace's name, what it's about, and the instructions: read `NOTES.md` before starting, update it before finishing a task or after an answer worth keeping, and keep the topic's files in the folder. Codex reads `AGENTS.md` on its own.
- `CLAUDE.md`: one line, `@AGENTS.md`, so Claude Code reads the same instructions.
- `NOTES.md`: where agents keep what they learned. It's plain text; you can read and edit it too.
- `.agenticious/history.md`: Agenticious adds a line for each task finished in the workspace, with the agent's summary. It only adds to this file where it is already there, so other folders are never written to.

A new folder isn't a git repository, so agents there work in the folder itself (no worktree). The first agent in it asks once whether to trust the folder; open its terminal to answer.

**Where the models come from.** The **Model** list starts with **Default** (whatever the agent is set to use on its own), then one choice per model family that always runs that family's newest version, with the version beside it. **Use a different version…** at the bottom opens every version, grouped by family; a version picked there stays until you choose another, and the list shows it as **this version**. For Claude Code the families are Fable, Opus, Sonnet and Haiku, started with `claude --model opus` and the like, which always runs the newest Opus; the versions are the model ids Claude Code keeps in `~/.claude.json`. For Codex the families come from the models Codex lists in `~/.codex/models_cache.json` (GPT-6.2-Sol and GPT-6-Sol are both Sol), and choosing one starts the newest listed model of that family by its id. Codex refreshes that list whenever it runs, so a new Codex model shows up once a Codex version that knows it has run. If another app's older Codex rewrote the list, Agenticious uses your Codex's own list instead (see **Updates**). If one is still missing, update Codex. **New models** in **Preferences → Background refresh** (every hour by default) compares those lists with what it saw before, for the agents you use. Anything new opens a pop-up in the main window once (it waits while the Summon window or the welcome guide is open). **Use it** chooses that model's family for its agent and opens the Summon window; **Got it** closes it. The model keeps a **NEW** tag in the model list until you open that agent's list. For Claude it reads the model ids Claude Code keeps in `~/.claude.json` and reports a family's newest version when it's one it hasn't seen, such as Opus 5.6. The first check only remembers what's there.

Provider icons use monochrome template rendering. The Claude mark comes from the official Claude desktop app (`TrayIconTemplate@3x.png`); the OpenAI mark used for Codex comes from the official ChatGPT app (`webview/assets/openai-logo-regular-ceb75a1754fa.svg` in `app.asar`). Their trademarks belong to Anthropic and OpenAI.

### Permission requests

When Claude Code is about to ask whether it may run a command, edit a file, or use another tool, the request appears as a card pinned at the top of Activity, and the agent's status becomes **Permission required**: orange with a lock, in the sidebar, the overview, the agent's banner, the dock badge, and the menu-bar count. The card shows what Claude sent, as it sent it: the command, the file with the text to replace and its replacement, a new file's contents, the URL, or the raw input of any other tool, plus the folder Claude is working in. Any other field of the input is listed under **Also sent**, because **Allow** approves the whole input, and a command Claude asked to run outside its sandbox says so beside the buttons. Nothing is rendered as Markdown or cut short by lines, and characters that could hide or reorder a command are spelled out as their code points: escape sequences, right-to-left overrides, zero-width and other invisible characters, and every blank other than the ordinary space. Claude's own words (its description of a command, and what it asks of a fetched page) never run, so there the no-break and ideographic spaces, joiners and the emoji selector that ordinary writing uses are left as they are; commands, file paths and file contents are always spelled out. A long block says how long it is at its top.

While the request keeps a fair share of the card above the buttons, at every text size, only the request scrolls and the buttons and any warning stay pinned under it. **Allow** and **Allow, and don't ask again** stay off until the end of the request has been on screen there: a short request needs no scrolling, and a long one says there is more below. In a pane too short for that, the whole card scrolls instead, and since the buttons could then be on screen without the request, **Allow** and **Allow, and don't ask again** are off, with a line saying to make the window taller or answer in the terminal; **Deny**, the note and **Answer in terminal instead** still work. A request with a part too long to draw (over 60,000 characters) can be denied or handed to the terminal from the card, but not allowed.

- **Allow** lets this one call run.
- **Deny and stop** refuses it and ends Claude's turn, like **No** in its own menu; the reply box then waits for your next message. Type a note first and the button reads **Deny with note**: Claude is told the call was rejected, gets your note, and carries on. A subagent is always told and carries on.
- **Allow, and don't ask again** is offered only when Claude itself suggests remembering allow rules, and only when all of them are kept for this session or all are saved in the folder's `.claude/settings.local.json`. The row names the rules and where they go, and applies Claude's suggestion unchanged. Suggestions that switch the permission mode, add folders, write to shared or user-wide settings, or mix the two places are not offered here; choose those in the terminal.
- **Answer in terminal instead** takes the card away and opens the terminal.

The buttons wake a moment after a card appears, so a click meant for the previous card can't answer the next one, and **Allow** has no keyboard shortcut. A decision is sent only by a click on a card that is still waiting. Everything else gets an empty reply, which Claude reads as no answer and leaves to its own menu: a key typed in the terminal, the tool already ran, Claude's turn ended, the agent was paused, archived or ended, a thirteenth request arrived while twelve were waiting, or Agenticious quit. Nothing is ever allowed for you. A note to Claude is sent up to 2,000 characters, and the card says when one runs longer.

A request alerts as soon as its card appears, with one exception: while you are at that agent's own terminal, where Claude's menu is already in front of you, a main-agent request stays silent, and alerts only if it is still unanswered when Claude sends its own notice about six seconds later. A subagent's request always alerts at once. The macOS notification for a request has only **Open**: a banner can't show the command, so it never answers one.

Claude's own menu stays open in the terminal the whole time, and whichever is answered first wins. A key typed in the agent's terminal takes the card away and leaves the status to Claude's own signals: **Working**, then **Permission required** if its menu is still waiting about six seconds later. (If the status underneath would open the reply box, it shows **Permission required** instead until Claude's turn ends, so a reply can't be typed onto a menu the key may have left up.) The tool running because you said yes there removes the card too. **Answer in terminal instead** keeps **Permission required** with the request named until Claude is seen to move on: the tool runs, Claude starts something else, or, for the main agent's own request, its turn ends. If Claude's hook goes away without an answer, the card goes and the status asks you to continue in the terminal. For some commands Claude's menu carries a safety warning that it does not pass on; the card then says so beside the buttons, and it is worth reading in the terminal before allowing. A background subagent's request is the exception: it shows only as a card, titled with the subagent, until you answer it or hand it to the terminal, where its menu then appears. While a subagent's menu handed over that way is unanswered, the reply box stays closed, since a typed reply would land on that menu; it opens again when that call finishes or fails, when the subagent stops, or once Claude has written that call's result to the subagent's log (a subagent stopped mid-run sends no hook), which is checked when the main agent next reports in. The subagent's other calls don't count, since read-only calls run side by side with a menu, and neither do other subagents' calls, which leave any wait handed to the terminal in place. Its **Permission required** then clears at the main agent's next turn end or prompt. Archiving hands held cards back the same way, so if the agent outlives a failed archive, the box stays closed onto the menus that brings up. Requests queue per agent, one card at a time with a count of those waiting, and a held request waits up to a day.

Questions and plan reviews keep their own paths. Startup prompts, sandbox network prompts, and anything else Claude asks without this hook are answered in the terminal; when Claude reports one as a permission prompt, the status still reads **Permission required**. Codex has no approval hook, so its approvals stay in its terminal and show up here only if the agent calls `need_human`. The hook is written when an agent starts or resumes, so an agent from before this version gets cards after its next **Resume**.

### Subagents

When a Claude agent starts subagents with its Agent tool, they are not listed in the sidebar: the sidebar shows one card per agent. Their work shows in the agent's own terminal. Subagents run inside their agent's process, so they have no terminal or controls of their own: pausing or ending the agent stops them, and you talk to them through the agent. When a subagent asks for permission, its card in Activity is titled with the subagent's description.

### Cleanup tasks

Agents often make things outside their worktree's files: a test database, another git worktree, a dev server, a Docker container. The built-in prompt asks them to register a command that removes each one with the `add_cleanup` tool as soon as they create it. The agent's page lists these under its cleanup tasks with the whole command. An agent's command runs only after you choose **Approve**: text the agent read (a file, an issue, a web page) could trick it into registering anything, and cleanup runs on your Mac outside the agent's sandbox. Unapproved commands are skipped when the agent is archived, with a note; approve them and use **Retry archive cleanup** to run them. Commands saved by earlier versions keep running as before. You can drop any you don't want.

For commands every agent in a workspace needs, right-click the workspace in the sidebar and choose **Cleanup commands…**. Enter one per line; lines starting with `#` are skipped. For example:

```sh
bin/spring stop
```

Both kinds run whenever the agent is archived: **End agent**, **Mark as finished**, **End session**, and **Archive**. They run after the agent's processes are stopped and before its worktree is removed, in a login shell in its working directory, with `AGENTICIOUS_WORKTREE`, `AGENTICIOUS_BRANCH`, `AGENTICIOUS_DIRECTORY`, `AGENTICIOUS_PROJECT`, and `AGENTICIOUS_SESSION` set. Each command gets two minutes. A failed command is reported and kept, so **Retry archive cleanup** runs it again; workspace commands run on every attempt, so make them safe to repeat.

### Ended tasks

Agents report **Ended** with the `end` tool when you cancel work, ask them to stop, or hand it to another session. This clears Needs you while retaining the reason and unfinished steps; it does not claim success or archive resources. Clear final stop-and-handoff messages are also recognized from provider completion notifications for older sessions. Questions, conditional suggestions, and ordinary pauses are not treated as endings. For an already-stale session, right-click its card and choose **Mark as ended**. Archive remains the action that stops processes and cleans up resources. A new plan or resumed session can start work again.

## Ongoing sessions

In **Settings → Task presets**, edit a preset and choose **Task** for a job with a clear finish or **Ongoing**
to work together over multiple turns. The three ongoing starters have different instructions.

- **Chat** researches a question or talks through an idea. It waits for an explicit request before changing code.
- **Iterate** implements a change without requiring a ticket, runs relevant checks and waits for feedback.
  Work stays local until you ask to publish. When working on your open pull request, the agent pushes each completed iteration.
- **Prototype** asks for a quick local experiment. It skips test writing, checks, commits, pushes and pull requests
  unless requested. These are instructions to the agent. Project and provider rules can still apply.

For a git project, check **Own worktree** for an isolated copy or turn it off to work in the current checkout.
Choose **Start session**. In **Conversation**, use **Show tool calls** to see what the agent did. A step plan
is optional. When the agent replies, the session stays open for your next message, even if all steps are done.
**End session** stops the agent, saves the conversation in History and runs cleanup. Worktrees with uncommitted
changes are preserved.

## Contributing and license

Bug reports, ideas, and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md).
Report security problems privately as described in [SECURITY.md](SECURITY.md).
Agenticious is released under the [MIT License](LICENSE).

Keep screenshots and UI captures outside the repository, including temporary files used for reviews.
Only app assets and reusable artwork belong in the source tree.
