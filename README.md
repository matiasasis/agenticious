# Agenticious

Run Claude Code and Codex side by side on your Mac. Give each agent a task or keep a conversation
open for follow-ups. The dashboard shows progress, questions and requests for approval.

[Download](#download) · [First steps](#first-steps) · [Features](#features) · [Replies and attachments](#replies-and-attachments) ·
[Presets and skills](#task-presets-and-skills) · [Updates](#updates) · [Release notes](https://github.com/matiasasis/agenticious/releases)

## Download

[Download Agenticious for Apple silicon](https://github.com/matiasasis/agenticious/releases/latest/download/Agenticious-macOS-arm64.zip)
or visit the [installation guide](https://matiasasis.github.io/agenticious/#install).
Requires macOS 14+ and Claude Code or Codex installed and authenticated.
Unzip the download and move Agenticious.app to Applications.
For a [Stream Deck](#stream-deck), download the [plugin](https://github.com/matiasasis/agenticious/releases/latest/download/Agenticious.streamDeckPlugin) and open it.

The app uses ad-hoc signing and has no Apple Developer ID signature or notarization.
If macOS blocks the first launch and you trust the download, try opening it once, then go to
**System Settings → Privacy & Security → Open Anyway** and confirm.
See [Apple's instructions](https://support.apple.com/en-us/102445). Organization policies may prevent this override.

## First steps

1. In the welcome guide, select the coding agents you use and add a workspace.
2. Click **+ Agent** beside a workspace or press **⌘N**. Choose **Custom task** for a specific job
   or **Chat** for an [ongoing conversation](#ongoing-sessions). In a Git project, **Own worktree**
   gives the agent a separate checkout.
3. Describe what you need in **Task input**. You can paste a screenshot with **⌘V** or drop images
   into Summon. Include some text even when you attach an image. Press **Return** to start or **Shift + Return** for a new line.
4. Open the agent’s card. Follow a task in **Activity** or an ongoing session in **Conversation**.
   When the agent is ready, [send a reply](#replies-and-attachments) or open **Terminal** to answer a startup prompt.

## What's new in 1.20.0

- **Read [questions](#activity-and-terminal) in context.** Questions and choices stay in the conversation after
  you answer, even with tool calls hidden. **Needs you** flags a required answer.
- **See why a [task](#ongoing-sessions) stopped.** An unfinished task can continue up to twice without another
  completed step. If it still needs help, its card explains why. **Ready** is for ongoing conversations.
  In Codex, review the [Stop hook](#how-it-knows-what-the-agent-is-doing) with `/hooks` to enable continuations.
- **Recognize a new [run](#run-titles) immediately.** Its card and header show the opening words of your request
  while the agent suggests a title.
- **Find the active [reply box](#replies-and-attachments).** A softer outline surrounds your message, attachments and controls.

See [all releases](https://github.com/matiasasis/agenticious/releases) for downloads, checksums and earlier changes.

## Features

| I want to… | Start here |
| --- | --- |
| Start a task or a conversation | [Summon and workspaces](#summon-and-workspaces) · [Model selection](#model-selection) · [Ongoing sessions](#ongoing-sessions) |
| Reuse a workflow | [Task presets](#task-presets-and-skills) · [Skills](#skills) · [Shortcuts](#shortcuts) · [Stream Deck](#stream-deck) |
| Run agents in parallel | [Worktrees](#worktrees) · [Folder trust](#folder-trust) · [Subagents](#subagents) |
| Follow progress and respond | [Activity and terminal](#activity-and-terminal) · [Images in agent replies](#images-in-agent-replies) · [Replies and attachments](#replies-and-attachments) · [Queued messages](#queued-messages) · [Permission requests](#permission-requests) · [Pull request links](#pull-request-links) |
| Find, resume or finish work | [Queue and History](#navigation-and-menu-bar) · [Resume all interrupted](#resume-all-interrupted) · [Run titles](#run-titles) · [Footer](#the-footer) · [Archiving](#archiving) · [Cleanup](#cleanup-tasks) · [Work to review](#work-to-review) · [Ended tasks](#ended-tasks) |
| Customize the app | [Theme](#theme) · [Cards](#settings-and-the-menu-bar) · [Status icons and colors](#status-icons) · [Text size](#text-size) · [Notifications](#notifications-and-sounds) |
| Check connections and usage | [Coding agents](#coding-agents-and-the-welcome-guide) · [Providers](#provider-diagnostics) · [Usage and refresh intervals](#usage-and-background-refresh) |
| Fix a startup issue or update | [Startup problems](#when-an-agent-doesnt-start) · [Updates](#updates) |

- **Your agents, your pick**: a welcome guide on first launch finds which of `claude` and `codex` your login shell can
  run. Agenticious then offers, checks and tracks usage only for the agents you use.
- **One card per agent** shows its status. Show the agent as a badge or plain text, or hide its name. Choose a color for each status. Open a card to see the full description, linked pull requests and cleanup commands.
- **[Sidebar navigation](#navigation-and-menu-bar)** marks the open agent and lets you page through workspaces without a scroll bar.
  Drag workspaces into your preferred order. Summon uses the same order.
- **Session mode** lets you choose between a task the agent finishes and an ongoing conversation you end yourself.
- **Step cards** show the plan and progress of agents in Task mode.
- **[Unfinished tasks](#ongoing-sessions)** can keep working after a reply. If a task needs your help,
  **Needs you** explains why.
- **[Sign-in alerts](#signing-in-again)** show how to get a running Claude Code or Codex agent moving again when it loses access.
- **[Files in Codex replies](#activity-and-terminal)** let you show a file in Finder or open a shared document in your browser.
- **[Codex status updates](#activity-and-terminal)** show what happened in the browser alongside the reply.
- **"Needs you" and "Permission required" float to the top** with the reason. You also get a dock badge, a sound and a menu-bar counter.
  An ongoing session that has replied shows **Ready**: follow up whenever you like.
- **[Questions](#activity-and-terminal)** appear in the conversation and stay there after you answer.
- **Messages you can copy**: the app's messages and confirmations open in its own window and follow your text size.
- **Approve in place**: when Claude asks to run a command or change a file, the request is pinned at the top of
  Activity. Review the details there or answer in the terminal. Codex approvals stay in the terminal.
- **Follow up on a Done task** with **Continue**. The reply box opens in Activity.
  **Send** gives the agent your next message. **Cancel** keeps your draft and leaves the task complete.
  [Activity](#activity-and-terminal) also shows the messages you send.
  Only messages you wrote appear under **You**.
  To archive the task, choose **Mark as finished** on the right of its sidebar card.
- **Context compacted** marks where a long conversation was summarized. Click it to read Claude’s summary.
  See [Activity and terminal](#activity-and-terminal).
- **[Queued messages](#queued-messages)** let you write while the agent works. They go out when the conversation is **Ready** or the task is **Done**.
- **[Theme](#theme)** and **[Conversation style](#conversation-style)** set how the app looks and how much of the agent’s work you see.
- **[Replies and attachments](#replies-and-attachments)** let you send screenshots, attach files and check context usage.
  Click an agent in the sidebar or on Home to start typing in its reply box.
- **[Cleanup tasks](#cleanup-tasks)** let you review commands when you finish a task or approve them together in **Cleanup**.
- **[The footer](#the-footer)** opens History, Cleanup and Work to review from any screen.
- **[Work to review](#work-to-review)** finds changes in idle Git worktrees. Ask an agent what’s worth keeping after cleanup or run an optional project check.
- **Software updates**: check Agenticious, Claude Code, Codex and Oh My Zsh in Settings → Updates. The globe shows how many updates are available.
  Install an Agenticious update once no agent is working.
- **The real terminal** is one click away. Each agent runs in an embedded terminal (SwiftTerm) that keeps running when you close its window.
- **Usage**: session and weekly limits for each agent you use. Codex's come from its session logs. Claude's come from the status line
  of agents started here (until one has replied, you see an estimate of today's tokens instead). Usage and provider
  connection checks run while Agenticious is the active app, at intervals set in **Settings → Preferences → Background refresh**.
- **Summon from anywhere**: bind a key combination to a project, preset and agent configuration, or put your visible presets behind one Stream Deck key,
  and a floating Summon window opens over whatever you are working on. Click the project name in the title to see
  a compact list of workspaces with the parent folder under each name. Each project remembers its last preset.
- **Project icons and owners**: projects that have an icon of their own (favicon, app icon, logo) show it beside their
  name, and the sidebar shows who owns each repository.
- **Workspaces that remember**: create a workspace for a topic, with its own icon, and agents keep notes there that
  the next agent reads first, so you don't explain the topic twice. Agents start in the workspaces you add without
  asking whether to [trust the folder](#folder-trust).
- **New models, announced**: when Claude Code or Codex adds a model, a pop-up tells you, and the model is marked
  **NEW** in the Summon window until you've looked.
- **Recent inputs**: each task preset remembers what you started it with in each project, and the Summon sheet offers the last four
  to use again.
- **Text size**: scale all of the app's text, the terminal included, from 100% to 150%.
- **Start-up problems in plain sight**: if your shell's start-up stops to ask something, or the CLI can't start,
  the agent says so with what the terminal shows, instead of sitting at Starting.

## Replies and attachments

In **Activity** or **Conversation**, use the reply box when the agent asks for input or finishes a turn.
For a **Done** task, choose **Continue** first. You can also [queue a message](#queued-messages)
while the agent works.

Click an agent in the sidebar or on Home and start typing. A thin outline around your message,
attachments and controls shows which reply box has keyboard focus. If you have a draft, the cursor
goes to its end. Click the same sidebar card again to return to the box. Terminal and permission
prompts keep their usual controls.

| To | In the reply box |
| --- | --- |
| Send a screenshot or copied image | Paste with **⌘V**. You can send an image alone or add a question. |
| Attach one or more local files, including images | Click **+**, select files and choose **Attach**. The agent receives their paths on your Mac. |
| Remove an attachment | Click **×** on the preview or file name before sending. |
| Check context usage | Hover over the ring beside Send for the percentage used. **?** means no reading is available. |
| Send a message or start a new line | Press **Return** or **⌘Return** to send. Use **Shift + Return** for a new line. |
| Include code | Type three backticks on an empty line. Agenticious inserts the closing line. Optionally type a language name, then press **Shift + Return** and paste your code. |

The same code shortcut works in Summon’s **Task input**. Plain **Return** submits even inside a code block.

Each session keeps its own draft and attachments when you switch agents or answer a card.
Agenticious saves pasted images in the session folder when you send them and removes those copies
on archive. Files selected with **+** stay in their original location.

**Missing the + button?** [Summon](#summon-and-workspaces) gained the file picker in 1.9.0.
Image paste in replies shipped in [1.5.0](https://github.com/matiasasis/agenticious/releases/tag/v1.5.0).
The reply box gained the file picker and context ring in 1.6.0. Check your version next to **Agenticious**
at the top of the sidebar and open [Settings → Updates](#updates).

### Queued messages

The reply box stays open while the agent works, in tasks and ongoing sessions. Press **Return** and
the message joins the queue above the box. When a conversation is **Ready** or a task is **Done**, the first message
goes out. The rest follow one at a time, each after the next turn.

The end of the conversation stays in view above the queue, unless you scrolled up to read.

| To | In the queue |
| --- | --- |
| Send a message without waiting | Choose **Send now**, or press **Return** again in the empty box for the first one. The agent reads it at its next step and keeps the work it has done. |
| Change a message | Click the pencil. The message and its attachments move back to the reply box. |
| Remove one or all | Click the trash, or choose **Clear all** (**⌥⌘⌫**). |

A queued message never answers for you. If the agent asks a question or needs permission, the queue waits until you
respond. **Send now** also holds back when the terminal may be showing a menu, such as a Codex approval, because
Return would pick an option there.

Finishing a task with messages in its queue continues the task instead of archiving it. You get no “ready” alert between queued
messages. The queue lasts until you quit Agenticious or archive the agent.

Messages stay queued during background waits, after a denied request or interruption,
and when a task stops with unfinished steps. Check the last reply before sending a queued message yourself.

## Run

Building from source requires Swift 6.2 or later for SwiftTerm 1.99.6. The [packaged app](#download) includes its terminal.

```sh
script/run
```

`script/run` builds a signed local `.build/Agenticious.app` bundle, required for macOS notifications.
After updating, quit the previous app when its agents are no longer running, then run the script again.
In **Settings → Preferences → Notifications**, enable macOS notifications and accept the system permission prompt.
Notifications open the relevant agent; sounds and notifications can be toggled separately. Existing
settings from the bare executable are imported on first bundled launch.

See [Building](CONTRIBUTING.md#building) for the development requirements and test commands.

To launch a task directly from a fresh app process, supply `--task`. From a local build, try the following command.

```sh
.build/Agenticious.app/Contents/MacOS/Agenticious --task "Explain the test suite" --agent codex --dir "$PWD"
```

This starts the agent immediately. Supplying a directory adds it to your workspaces and runs the agent
in that folder without creating a worktree. Omit `--dir` for **No project** or `--agent` for Claude Code.
Use `--model` and `--effort` to override the provider defaults.

For UI inspection, combine `--snapshot-dir /tmp/agenticious-shots` with a screen option such as
`--settings`, `--skills`, `--preferences`, `--updates`, `--providers`, `--onboarding`, `--add-workspace [create]`,
`--finished`, `--session <uuid>`, `--new-agent [preset-id]` or `--summon-panel [preset-id]`.

## How it knows what the agent is doing

```
agent ──hooks / notify──┐
                        ├──► POST /hook/<session>/<event> on ~/Library/Application Support/Agenticious/events.sock ──► Agenticious
agent ──agenticious MCP───┘
```

Agents send reports over a Unix socket in your Library folder. If the path is too long for macOS,
Agenticious uses your private temporary folder instead. The separate Stream Deck listener on
port 47821 rejects agent reports.
Hooks call `/usr/bin/curl` with `--noproxy '*'`, so a proxy set in your shell doesn't catch them, and retry for a few
seconds if the app is briefly unavailable. The MCP bridge retries too, then keeps undelivered calls in
`~/Library/Application Support/Agenticious/outbox/` and sends them, in order, once the app is back.

| Signal | Claude Code | Codex |
|---|---|---|
| Chunk plan | `agenticious` MCP tools (`set_plan`, `update_chunk`); falls back to mirroring its TodoWrite list | `agenticious` MCP tools |
| Needs you | `Notification` hook for prompts, `need_human` tool | `need_human` tool |
| Sign-in required | `StopFailure` with `authentication_failed`, cleared by `auth_success` | `task_complete` with `unauthorized` in the session log |
| Permission required | `PermissionRequest` hook, held open while its card shows in Activity; `Notification` hook (`permission_prompt`) when only the terminal can answer | — |
| Tool finished | `PostToolUse` / `PostToolUseFailure` hooks, which also end a permission wait | — |
| Turn finished | `Stop` hook; background tasks or scheduled wakeups show as Waiting | `notify` (agent-turn-complete), or the turn's end in its session log when that notice is lost |
| Plan limits | `statusLine` command (`rate_limits`) | session logs |
| Done (Task mode) | `finish` tool or every step complete at turn end | Same |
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

The built-in instructions are in `Sources/Agenticious/ChunkingPrompt.swift`. Claude receives them through `--append-system-prompt`. Agenticious prepends them to the task for Codex.

Agent launch uses per-session settings apart from [folder trust](#folder-trust). Claude settings and MCP config are written to
`~/Library/Application Support/Agenticious/sessions/<id>/` and passed with `--settings` / `--mcp-config`. Codex uses `-c` overrides.
The Codex overrides replace your own `notify` setting for sessions started from Agenticious, and the Claude
settings replace your own `statusLine` there (it shows the model and both limits instead).

For [unfinished tasks](#ongoing-sessions), Agenticious can ask the provider to continue
through its `Stop` hook. Codex receives a per-launch hook that posts once to the private socket.
Use `/hooks` in Codex to review the command before trusting it. Agenticious leaves your trust settings alone.
If the hook is disabled, untrusted or unavailable, the completion notice or session log still flags unfinished work.
Claude reports interruptions through `Interrupt` and other turn failures through `StopFailure`.
Codex records them in its session log.

### Signing in again

When a running agent reports a sign-in failure, its card moves to **Needs you**.
Open the agent to see what to do. Queued messages stay put during sign-in.

- **Claude Code** — Choose **Open terminal** and run `/login`. The alert clears when Claude confirms
  sign-in. Give Claude a chance to continue before repeating your request.
- **Codex** — Run `codex login` in a separate terminal window. After signing in, choose **Open terminal**
  in Agenticious and retry your request there. The alert clears when Codex logs the new turn.

Agenticious never resubmits the failed request for you. Detection depends on the provider reporting
the failure. An idle agent may only report it when you next send a message.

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

### Folder trust

Claude Code and Codex ask whether you trust a folder the first time they work in it. Adding a
workspace to Agenticious already says you trust it, so with **Trust the workspaces you add (recommended)** on in
**Settings → Preferences → General**, Agenticious answers Yes for you before an agent starts there. It records the
answer where the agent keeps its own: `projects.<folder>.hasTrustDialogAccepted` in `~/.claude.json` for Claude Code,
and a `[projects."<folder>"]` table with `trust_level = "trusted"` in `~/.codex/config.toml` for Codex. An agent in a
worktree trusts its repository's main folder, which covers every worktree in it. Agenticious never changes a Codex
folder you already answered, trusted or not, and doesn't touch **No project** agents' scratch folder.

Turn the setting off to answer each folder's question yourself. Whenever Claude Code or Codex asks about a folder, the
agent shows **Needs you**; open its terminal to answer.

## Layout

| Path | What |
|---|---|
| `Sources/Agenticious/AgentLauncher.swift` | Builds the command line, hooks and MCP config per agent |
| `Sources/Agenticious/EventServer.swift` | Private Unix socket for agent reports and a separate loopback listener for Stream Deck |
| `Sources/Agenticious/EventInterpreter.swift` | Event → status / chunks |
| `Sources/Agenticious/AgentPermission.swift` | Permission requests: what a card shows, the hook replies, and when a held request is answered or handed back |
| `Sources/Agenticious/Views/PermissionCard.swift` | The permission card pinned at the top of Activity |
| `Sources/Agenticious/Views/AppDialog.swift` | The app's own messages and confirmations, shown in place of macOS alerts |
| `Sources/Agenticious/SessionStore.swift` | Running sessions, terminal processes, dock badge |
| `Sources/Agenticious/SessionDatabase.swift` | Saved tasks, plans, statuses and conversation IDs |
| `Sources/Agenticious/Views/MessageComposer.swift` | The message box shared by replies and Summon's **Task input**: text, pasted images and attached files |
| `Sources/Agenticious/Views/ReplyComposer.swift` | The reply box around it: when a reply can be sent, and the context ring |
| `Sources/Agenticious/MessageDraft.swift` | Draft text, selected files and pasted images for one reply or task |
| `Sources/Agenticious/SentAttachments.swift` | Separates your words from the attachment paths the agent received, for Activity |
| `Sources/Agenticious/UpdateCenter.swift` | App and coding agent update checks |
| `Sources/Agenticious/ShellStartup.swift` | How far an agent's login shell got, and whether it waits for you |
| `Sources/Agenticious/ProcessExitWatch.swift` | Notices an agent's process ending |
| `Sources/Agenticious/UsageMonitor.swift` | Codex and Claude plan limits |
| `Sources/Agenticious/ModelCatalog.swift` | The model families, versions and thinking efforts the Summon window offers for each agent |
| `Sources/Agenticious/ProjectDetails.swift` | Finds a project's own icon (the most recently changed favicon, touch icon, app icon or logo) and its repository owner |
| `Sources/Agenticious/NewWorkspace.swift` | Creates a workspace folder with its icon and the notes agents keep there; adds finished tasks to its history |
| `Sources/Agenticious/Views/FooterBar.swift` | The footer: History, Cleanup and Work to review, and the broom icon |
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

For a git project, the Summon window can run the agent in its own worktree, so parallel agents don't edit the
same checkout. Agenticious creates `<repo>/.claude/worktrees/<task-slug>` on a new `agenticious/<task-slug>` branch
from the current `HEAD`. It adds that folder to `.git/info/exclude` (local only, nothing committed), so it stays
out of `git status`. Because the folder sits inside the repo, Claude doesn't ask to trust each new worktree.

Right-click an agent and choose **Delete worktree** once it has stopped, background work has finished
and its [cleanup list](#cleanup-tasks) is clear. Git keeps the branch and refuses to remove a worktree
with uncommitted changes. Deleting the folder prevents resuming the agent there.

## Task presets and skills

A task preset is a mission you run often, saved once. Pick it at the top of the Summon sheet, type the task input
(a ticket, a PR link, a few words), and the agent starts with the preset's prompt, your input in place of `{{input}}`,
and the preset's skills. Skills are optional in the Summon sheet: without any, Claude Code and Codex still use their
own installed skills, and the project's, when they fit the task. **How presets work** at the top of **Task presets** walks through the same steps.

Click the gear beside **Providers** in the top bar or press `⌘,` to open **Settings**.
Choose **Task presets** to create, edit or delete presets.

- Start with **Custom task**, **Implement**, **Review PR**, **Resolve & merge**, **Fix CI**,
  **Ask for review** or **Technical discovery**. For a conversation, try
  [Chat, Iterate or Prototype](#ongoing-sessions). Check the prompt before starting a preset that posts feedback or merges work.
- Choose **New preset** or **Edit preset**. Pick an icon and session mode, set the card title and prompt,
  then expand **Preview the full prompt** to check a sample before choosing **Save preset**.
  If you omit `{{input}}` from the prompt, Agenticious appends your input.
- Under **Order in the Summon sheet**, **Most used** puts Custom task first and sorts the others by use.
  Choose **As arranged** to drag cards into your own order. Stream Deck follows that saved order.

Each preset has a name, description, session mode, title, prompt, and optional skills. Use `{{input}}` in the title
or prompt for the task's input. Every task uses one required text area for the request and context.
Selected skill references are appended automatically. The Custom task is editable and always
remains available. Changes affect new tasks. Existing conversations keep their original prompts and modes.

Choose **Hide** to remove a preset from Summon and Stream Deck. **Show** restores it with its prompt,
skills, recent inputs and position intact. A shortcut targeting a hidden preset still works.
If a project’s last preset is hidden, Summon falls back to **Custom task**.

To archive finished tasks automatically, edit a **Task** preset and enable **Auto-finalize**.
Summon flags it before you start. When the final reply ends and the task is **Done**, Agenticious
stops the agent, moves the task to History and runs [cleanup](#cleanup-tasks), which can remove
its worktree. Leave it off (the default) to review the result or ask follow-ups.
Ongoing sessions always wait for you to end them.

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
chat starts with it. The app trims whitespace and skips images and attached files. Reusing an input moves it to the front.
The app keeps 20 inputs per project and preset in `~/Library/Application Support/Agenticious/project-prompt-history.json`.
Deleting a preset drops its history across projects. Inputs stay on this Mac. A missing or damaged file leaves the row empty.
Older versions saved inputs without project information, so project histories start empty after upgrading.

### Shortcuts

Open **Settings → Shortcuts → New shortcut**. Click **Record shortcut** and press the keys together,
for example `⌃⌥R`. Include ⌘, ⌃ or ⌥ unless you use a function key. Esc cancels recording. Standard shortcuts
such as ⌘V, ⌘S and ⌘Q stay available to other apps.

Choose a saved workspace, **No project** or **Last project**. Pick a preset (including Chat) or use the project's
last preset. Keep the last agent settings or choose Claude Code or Codex, a model and thinking effort. Worktree
choices apply to all presets in Git projects. For example, one shortcut can open Review PR in your app with Opus
at high effort and another can open Review PR in your website with Codex. Each key combination works system-wide
and must be unique.

Press the keys in any app while Agenticious is running. The floating Summon window opens with your choices.
You can change them before starting. Press another shortcut to switch the setup while keeping the text and
images in the window. Choose **Start agent** or **Start session**, press **Return** in Task input or use **⌘Return**.
Choose **Cancel** or press Esc to close the window. When working in another app, the agent starts in the background. From Agenticious, the main window turns to the new agent.
In **Settings → Preferences → General → Summon window opens**, choose the main display,
the display in use or the window in use.
Shortcuts need no Accessibility permission.

Existing preset shortcuts move automatically to `~/Library/Application Support/Agenticious/shortcuts.json`
and keep using the last project. Edit or remove them in **Settings → Shortcuts**. The list flags unavailable
projects, presets, disabled agents and keys macOS refuses. If another app already uses a key combination,
you may need to choose a different one.

### Stream Deck

The plugin in `streamdeck/` puts every visible preset on a 15-key Stream Deck behind one key. The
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

### Skills

**Settings → Skills** browses `SKILL.md` files from personal `.agents/skills`, `.codex/skills` (respecting `CODEX_HOME`),
`.claude/skills`, `/etc/codex/skills`, project skill folders up to the repository root, and Codex/Claude plugin
caches. Add other locations with **Search folders**. Symlinked folders are followed and identical files are
shown once. Cached plugins are labeled as such: a cached skill does not mean its plugin or tools are enabled.

Select a skill to inspect its instructions or reveal its file. Choose **New skill** to create a personal or
project skill for Codex or Claude Code. For a project, select its folder first, then turn on
**Only this project** in the editor. Project skills live in
`.agents/skills/` for Codex and `.claude/skills/` for Claude Code. Use **Refresh** after adding one outside
the app. You can edit personal and project skills here. Plugin-cache and system skills are read-only.
Edits preserve the complete Markdown file and reject a save if another editor changed it in the meantime.

Use **Choose skills** in a task or preset to attach skills. Agenticious asks the agent to read the selected
absolute paths and resolve supporting resources from their skill folders. Missing or unreadable selected files
prevent launch with an error; attaching a skill does not install its tools or enable its plugin.

## Using the dashboard

### Navigation and menu bar

When a task shows **Done**, choose **Continue** on its card or at the bottom of the task to ask a follow-up.
If the agent has stopped, Agenticious reopens the saved conversation when its ID and working folder are still available.
The original task stays complete until you send a message.

The sidebar groups active agents by workspace. Use **Add workspace…** beside **Workspaces** to open
a folder or create one. Click the arrow next to a workspace to collapse its cards. Right-click the
name to set **Cleanup commands…**. Use **Add workspace** to keep a workspace visible
when empty or **Remove workspace** to hide it once its last agent leaves the queue.
Removing a workspace leaves its files and agents in place.

Drag a workspace name or its handle onto another workspace. The line shows where
the workspace and its cards will land. You can also right-click the name and choose **Move up**
or **Move down**. Agenticious remembers the order on this Mac and uses it in Summon (⌘N).
New workspaces appear at the end, just above **No project**. If a removed workspace
still has agents in the queue, moving it won’t add it back.

Select a card to see its messages, or right-click for session actions.

A small triangle connects the selected card to the open agent’s pane.
The triangle and the line along the pane use the agent’s status color.
The workspace list scrolls without a scroll bar. Use the mouse wheel or trackpad, or click the
up or down arrow to move a page at a time. A faded edge shows where there’s more to see.

- **Pause** stops a task’s process and keeps its conversation and worktree. **Resume** reopens it.
  After a restart, work that was running appears as **Interrupted**. Resume requires the working folder.
- **Mark as finished** moves a completed task to **History** and runs [cleanup](#cleanup-tasks).
  Choose **End session** for an ongoing conversation. For automatic archiving of completed tasks,
  see [Auto-finalize](#task-presets-and-skills).
- **History** lists archived agents newest first, 20 per page. Search by task, workspace, branch or provider.
  Combine words across fields, such as a project name and `Codex`. Open a result and choose
  **Move to Queue** to restore the card. A deleted worktree stays deleted.
- **Mark all as finished** moves eligible Done tasks across workspaces to History. You get one review if commands need approval.
- Right-clicking a card and choosing **Remove** deletes its saved entry and stops a running agent.
  Use **Archive agent** instead to keep History and run cleanup.

Below the Agenticious name at the top of the sidebar, **Agents** counts tasks outside history,
**Working** counts starting or actively working agents, and **Needs you** counts agents blocked
on your input or approval, including **Permission required**. Waiting and idle processes do not count as working.

#### Resume all interrupted

After a crash, update or restart, click **Resume all interrupted** above
**Mark all as finished** in the sidebar. The button appears only when at least one **Interrupted**
session in the queue can resume. It reopens all eligible sessions across workspaces and keeps
your current selection. Paused and ended sessions stay stopped, and History stays untouched.

#### Run titles

A new card and its header show up to the first six words of your request. An ellipsis marks a
shortened preview. The agent suggests a 4–10 word title using `set_title`. The preset name appears
above it and the original request below. The title stays in place as you follow up. If the first
turn ends without a title, the run uses the preset’s usual preview.

Double-click the title in the run details or click the pencil. You can also right-click a card in
the sidebar, Queue or History and choose **Rename**. Edit the title and choose **Save**.
You can rename a run at any time, even before a suggestion arrives. Your title survives restarts
and the agent can’t overwrite it. Cards in the sidebar, Queue and History show the original
input below the title. Open the run to read the full request.

In **History**, search by preset, current title or original request. You can combine a word from
the title with a workspace, branch or provider.

#### The footer

A thin bar along the bottom of the window stays in place on every screen.

| Icon | Opens | What it shows |
| --- | --- | --- |
| Clock with an arrow | **History** | The tooltip counts your finished agents. |
| Broom | [Cleanup](#cleanup-tasks) | The number of commands to review, in orange. It is dimmed at zero, and a spinner replaces it during cleanup. |
| Page with a magnifying glass | [Work to review](#work-to-review) | The number of findings. It appears only when there are some. |

Rest the pointer on an icon to see its name and details.
**Resume all interrupted**, **Mark all as finished**, warnings and update cards stay in the sidebar.

### Usage and background refresh

Click the Agenticious icon in the macOS menu bar to open **Usage & limits**. Check the reported
usage and reset time for each window, choose **Refresh usage** for a new reading, or **Open Agenticious**
to return to the dashboard. If Claude has yet to report limits, its token count for today is an estimate.

The top bar shows account usage and Codex model availability separately. Codex account percentages
come from local logs. With your existing Codex sign-in, Agenticious also checks whether each
reported model is available or has reached its limit and shows a reset time when provided.
If a refresh fails, the last result is labeled as previously reported.

In **Settings → Preferences → Background refresh**, choose how often each check runs while the app
is in front. **Use recommended for all** restores six hours for provider connections, five minutes for
usage limits and one hour for new models. An overdue check runs when you return. Provider connections
can also be set to **Only when I press Refresh**. [Automatic update checks](#updates) have a separate schedule.

[Work to review](#work-to-review) adds an optional check for changes in Git worktrees.
**Use recommended for all** returns it to manual checks.

### Notifications and sounds

In **Settings → Preferences → Notifications**, choose **Enable macOS notifications** and accept the prompt.
If macOS has blocked alerts, choose **Open System Settings**. Use **Send test notification** to check delivery.
**Play sounds** works independently of banners. Choose **Preview sound** to hear an example.

Click a notification to open the agent. The available actions depend on the event.

| Notification | Action |
| --- | --- |
| Finished its turn | **Reply…** sends a message from the banner. |
| Mission complete or Ended | **Archive** starts archiving and opens the review if cleanup needs approval. |
| Stopped unexpectedly | **Resume** opens the agent if it’s still running or tries to reopen its conversation. |
| Needs you, Permission required or Didn’t start | **Open** shows the agent. Review commands in the app or terminal. |

### Updates

Open **Settings → Updates** and choose **Check for updates** to check Agenticious and your enabled
coding agents. For Agenticious, choose **Install when agents finish** (download now, install once no agent is working)
or **Install now…** (install right away) when offered, or **Restart now** when the update is ready.
The **Agenticious → Check for Updates…** menu item opens the same screen and runs the same checks.

Agenticious uses Sparkle for app updates and the coding agents’ release feeds for their updates. The globe in the top right shows the number of updates available and opens a shortcut to the list. Provider checks use the login shell for the last Summon workspace. Choose **Update** to run the provider’s updater or Homebrew for a cask, then Agenticious checks the installed version again. Provider updates take effect for new processes.

**Oh My Zsh.** If your login shell loads Oh My Zsh when started in your home folder,
Settings → Updates shows its installed revision and any available update. **Update** runs Oh My Zsh’s
own updater and verifies the result. Agenticious leaves your shell settings alone and doesn’t install
Oh My Zsh for you.

With **Check for updates automatically** on, Agenticious checks enabled coding agents and Oh My Zsh
at launch and every six hours, even in the background.
A sidebar card offers **Update** and **Later**. Each tool waits for you to choose **Update**.
If notifications are on, you get one per version that opens **Settings → Updates**.
**Later** hides the card until a newer version appears. You can also choose **Later** for coding agents
in Summon. Settings → Updates and the globe still list the update.

Codex's model list is shared with any other app that runs Codex, and it records which Codex version fetched it. When that
version is newer than the Codex your agents run, picking a model other than **Default** in Summon says the model may need
the newer Codex, with **Update** and no **Later**: OpenAI refuses new models to older Codex versions, with a message about
ChatGPT accounts. When the list is older than your Codex instead (a session still running an older Codex in another
app rewrote it), Agenticious asks your Codex for its own list with `codex debug models` when it checks for updates, keeps
it in `~/Library/Application Support/Agenticious/codex-models.json`, and shows whichever list came from the newer Codex.
When Codex ends a turn on an error, Activity shows it as **Codex stopped**; for a refused model it adds a
note with **Update**, or says Codex is already up to date, so you can resume the agent or summon a new one.

Background downloads and automatic restarts apply to Agenticious itself. With **Restart to update once no agent is working**
enabled, the app waits for two idle minutes and gives you a minute to postpone the restart.
An agent counts as working while it starts, works, or waits on background work; agents waiting for your reply don't.
**Install when agents finish** uses the same wait for that one update, even with the setting off,
and Agenticious opens again by itself after installing.

### Settings and the menu bar

Open **Settings** for **Task presets**, **Shortcuts**, **Skills**, **Preferences** and **Updates**.
The sidebar stays visible. Choose **Back to queue** to return to the overview. The macOS menu bar
shows an “A” with a spark and a count when agents need your attention.

In **Preferences**, use **General** for worktree defaults, [workspace trust](#folder-trust) and Summon window placement, **Coding agents**
to choose providers, and **Appearance** for the [theme](#theme), text size, task cards and status colors. **Notifications** controls alerts. **Background refresh** sets how often the app checks
provider connections, usage limits and new models while active.

In **Appearance → Task cards**, select **Sidebar** or **Home**. Choose **Regular** or **Compact**
and preview the result. Each size and location remembers its own settings. For example, keep the
step count, hide the progress bar or show the worktree folder beside the branch. Questions and
errors stay visible. If you hide sidebar actions, open the agent to use them.
**Pending cleanup** shows how many of an agent’s [cleanup commands](#cleanup-tasks) need review. It is off until you turn it on.
Messages and confirmations appear in the app and let you copy their text.

Under **Agent**, **Badge with logo** shows the name and logo,
**Plain text** shows the name alone and **Hidden** leaves it off the card. Existing choices are preserved.
The preview sits beside the list of details in wide windows and below it in narrow ones.

#### Status icons

Each status has its own icon, even when you hide **Status text**.
Look for a lime speech bubble when a conversation is **Ready**, a green checkmark
for **Done** and a gray stop square for **Ended**. A rotating gear means **Working**.
Turn on Reduce Motion in macOS to keep it still. Your custom status colors still apply.
Choose **Soft gray** for Ready to match the previous default.

In **Appearance → Status colors**, select a status and choose a swatch or **Custom** color.
The preview shows the result on a card. **Restore defaults** resets all status colors.

### Theme

In **Settings → Preferences → Appearance → Theme**, choose **Agenticious** (the default) or **BlackFox**,
a near-black look with bright text and mint and blue accents. The whole app changes at once, open terminals included. Your
[status colors](#status-icons) stay as you set them, and Stream Deck keys keep the Agenticious colors.
Agents that choose their own exact terminal colors keep them.

BlackFox is inspired by [BlackFox for Zed](https://github.com/matejcerny/BlackFoxZed) by Matěj Černý.
Launching with `-appTheme blackfox` starts the app in that theme.

### Archiving

Choose **Archive** for a task or **End session** for an ongoing conversation. You can also right-click
a card and choose **Archive agent**. **Mark as finished** uses the same [cleanup](#cleanup-tasks).

Archiving stops the agent and its child processes, releases the terminal and removes the session’s
launch configuration. After a restart, Agenticious identifies leftover processes by their session markers.
It preserves History and Git branches. It keeps worktrees with uncommitted changes, another queued
agent or pending cleanup approval. The main checkout and shared scratch folder stay in place.
Archived activity loads once without background polling.

### Conversation style

**Settings → Preferences → Appearance → Conversation style** sets how **Activity** and **Conversation** show the agent’s work.
It applies at once, to every agent.

| Style | What you see |
| --- | --- |
| **Simple** (default) | A closed block for each thing the agent does, on one line, with its own description when it gives one. Your messages use the regular font. |
| **Code** | Commands and file changes start open. A command shows its folder, its first 10 lines and the first 6 lines it printed (14 when it failed). File changes show their first 10 lines, removed ones marked `-` and added ones `+`. Your messages use a code font. |

**Show tool calls**, in the same place in Settings, shows or hides the blocks for every agent and preset. It’s off until you turn it on.

### Text size

**Settings → Preferences → Appearance → Text size** scales the app's text from 100% to 150% in steps of 10%, and applies as you choose: the main window with its sheets and popovers, the menu bar panel, the floating Summon window, reply boxes, and the embedded terminal, which reflows to the new size. **View → Make Text Bigger** (**⌘+**, or **⌘=** without Shift), **Make Text Smaller** (**⌘−**), and **Actual Size** (**⌘0**) do the same from the keyboard while the main window is in front. Symbols set in text grow with it, and a box that holds text grows where the text would otherwise be cut off; spacing, corner radii, and decorative sizes stay as they are. Menus, tooltips, segmented controls, and the menu bar itself are drawn by macOS and keep the system's size. The app's own messages and confirmations follow the text size.

macOS apps do not follow a system-wide text size on their own, so this is the app's own setting. It is stored as `textScale`: launching with `-textScale 1.3` tries a size for one run without saving it; choosing a size in the app during that run takes over from the argument and is saved.

### Coding agents and the welcome guide

The first time Agenticious opens, a welcome guide asks which coding agents you use. It looks for `claude` and
`codex` in your interactive login shell (aliases count) and starts with the ones it finds; for one it can't find it
shows the `npm install -g` command, and for one it finds, the command to sign in. It then lets you add a project
folder, choose whether new agents get their own worktree and whether to [trust the
workspaces you add](#folder-trust), and select starter presets. Unchecking a preset hides it.
Restore it with **Show** in **Settings → Task presets**. **Skip for now** closes the guide and keeps your
agent and preset choices as they were.

Change the choice later in **Settings → Preferences → Coding agents**, where **Show welcome guide** opens the guide
again. The Summon sheet, the Providers page and button, provider checks, and the usage limits in the top bar and menu bar show only
the agents turned on there; at least one stays on. Until you choose, both are on, as before.

### Provider diagnostics

Open **Providers** beside the usage meters. The globe can show a warning count. Choose
**Manage providers** to check account access and MCP servers in your home folder or a project.
Select **Refresh** or switch folders to check again. You can also
[change the refresh interval](#usage-and-background-refresh).

Claude checks MCP connections. Codex reports configured authentication, which doesn’t establish
whether a server is reachable. Session overrides and worktree settings can differ from the selected
folder. Agenticious omits raw output, server URLs and credentials. Run the displayed provider
commands in that folder for details, then refresh after fixing an issue.

Choose the folder under **Check in** before changing a connection. **Choose folder…** also adds
the folder to your workspaces. For Claude Code, open `/mcp` to approve or reconnect servers. In Codex,
use `/mcp` to inspect live connections and `codex mcp login <server-name>` in your shell for OAuth.

**Disconnect** removes the server’s saved configuration after confirmation. Shared or user-level
settings can affect other projects. To reconnect, add the server again and restart existing sessions
if needed. For Claude account connectors, choose **Manage in Claude**.

### Pull request links

Agent details show saved PR links above the step cards. Full HTTPS PR URLs in task text, Claude tool results, progress notes, and completion summaries are captured automatically. Agents use `set_pull_requests` to attach verified links as soon as they identify or create a PR, including every PR in a stack. Bare numbers must first be resolved against the actual repository by the agent. Links are deduplicated and kept across app restarts, including in History. Existing sessions can report links in progress notes even without the new MCP tool.

Click a step card to read its full title and note.

### Activity and terminal

Tasks open in **Activity**. Ongoing sessions open in **Conversation**. In both, **Show tool calls**
shows or hides the agent’s actions. Use **Follow latest** to keep new entries in view.
Scroll up to read and **Follow latest** keeps your place. Scroll back to the end, or turn it off and on, to follow again.

Web and email links open in their usual apps. File links reveal the selected file in Finder.

When Codex references a file on its own line, click the filename to show it in Finder
or the web address to open it in your browser. Hover to see the full path or address.
**Copy reply** includes the full path or address in place of the Codex markup.

A globe marks a browser update from Codex. Read the text beside it to see what
happened, including when Codex couldn’t reach a page. Other short status updates use an info icon.
**Copy reply** keeps the status text without the markup.

- Replies can include [local images](#images-in-agent-replies). A copy button appears under the last reply of each turn.
  Your messages sit in a bubble on the right.
- Images you attached to a reply appear as thumbnails under your text. Click one to open it. Attached files appear by name;
  click one to show it in Finder. An image whose saved copy is gone, such as after archiving, shows as **Image**.
  The agent still receives the paths, which you can see in **Terminal** or the provider's log.
- Each thing the agent does has its own block, closed on one line. Click it for the details, such as the command it ran or the lines it changed.
  A failure opens by itself. Long text starts with its first lines and a **Show full…** button.
- For software work, choose the **Code** [conversation style](#conversation-style) to see commands and file changes without clicking.
- **Show tool calls** is off until you turn it on, and the app remembers your choice.
  It covers every agent, and is also in **Settings → Preferences → Appearance**.
- The reply box fills the bottom edge. Its placeholder has the shortcut for a new line.

After you choose **Continue** on a **Done** task, your follow-up appears under
**You** in Activity once Claude or Codex records it.

Only messages you wrote appear under **You**, including ones you send while Claude is
working. Text the agent loads for itself, such as a skill’s instructions, stays hidden.

When a long conversation fills the agent’s memory, Claude or Codex summarizes the earlier
part and carries on from that summary. Activity marks the spot with a **Context compacted** divider.
Click it to read Claude’s summary. Codex doesn’t save a readable copy, so its divider has nothing to open.

Questions read like other messages in **Activity** and **Conversation**.
When the agent needs an answer to proceed, the sidebar and header show **Needs you**.
Optional questions can appear while work continues. Reply in the usual box for Codex,
including when it lists choices. For Claude’s choice card, use **Send answer**.
Recorded questions and choices stay in the conversation with **Show tool calls** off.

Use the [reply box](#replies-and-attachments) for messages and files. Choose **Terminal** or
**Respond in terminal** for startup prompts, Codex approvals and raw output. Switching tabs keeps
the agent running. You can scroll back to review earlier output. Agenticious checks the live screen
for prompts even while you’re reading older lines.

When Claude asks a question, pick the options on its card or use **Other**. Choose **Send answer**
or **Send answers** to respond through the held `PreToolUse` hook. **Answer in terminal instead** releases the hook and opens
Claude’s own menu. A question falls back to the terminal after a day. Claude’s
[permission requests](#permission-requests) have their own cards.

**Send answer** stays at the bottom of the question card. When the options need more
room than the pane can spare, they scroll inside the card, and **↓ More below** shows while some are
out of view. The card grows with your window and Text size and leaves room for the conversation
below it.

Activity reads the session's local Claude or Codex JSONL log about twice a second while visible, less often when the log is long. Claude sessions are matched by conversation ID. Codex uses its reported conversation ID or a unique marker added to new Agenticious prompts, never just the workspace folder. Older Codex sessions without a known ID may need to finish a turn before activity becomes available. Private reasoning records are not displayed. Provider log formats may change; when a log is unavailable, use the terminal.

The view reads up to the latest 4 MiB, shows at most 200 entries, and labels content truncated beyond 32 KiB per field. Activity history comes from the provider's log, so disabling or deleting those logs also removes that history from this view. No additional transcript copy is saved by Agenticious.

#### Images in agent replies

In Activity and Conversation, Claude and Codex can show local images in their
replies. Click a preview to see the original in Quick Look. Use the arrow keys to compare images
in a gallery. Right-click a preview for **Copy Image**, **Save Image As…** or **Show in Finder**.

If you see only a filename, ask the agent to include a Markdown image on its own line, such as
`![Dashboard](</tmp/Dashboard preview.png>)`. Put several images on consecutive lines for a gallery.
Relative paths start in the session’s working folder. **Copy reply** keeps the Markdown.

Previews read local PNG, JPEG, GIF, WebP, HEIC and TIFF files up to 64 MiB each. Web images
aren’t downloaded. If a local file disappears, reopening the conversation shows **Image unavailable**.
Save a copy before cleaning up temporary files or archiving a worktree.

### Summon and workspaces

In **Task input**, press **Return** or **⌘Return** to start and
**Shift + Return** for a new line. Use **+** to attach local files by path or paste images into the box.

**+ Agent** beside a workspace opens Summon for that workspace only, with its last preset.
**No project** has its own choice too. To switch projects in Summon, press **⌘N** or use a global shortcut.
**⌘N** starts with the selected agent’s project or the last workspace. Click the project name in the title
to switch workspaces and restore that project’s preset. An explicit preset from a shortcut or `--new-agent`
takes priority. Model and thinking effort are remembered separately for each provider.
**Task input** grows to take whatever room is left at the bottom of the window, and gives it back when an image, an attached file or a larger text size needs it. Removed workspaces are not restored as the default workspace. The sheet adapts to the available display size (up to 1080 × 920 points). Provider, **Model** and **Thinking effort** share one row, the last two as drop-downs; a model without a choice of effort shows **Not adjustable**. Below them, **Own worktree** (all presets in Git projects) and **Skills** sit side by side, and Skills takes the whole row when there's no worktree to offer.

**Project icons and owners.** Agenticious looks in each project folder once per launch, in the background. It reads only the usual icon folders: the top of the repository, `public/`, `static/`, `assets/`, `app/`, `src/app/`, `app/assets/images/` (and its `logos/` and `icons/`), `build/`, `src-tauri/icons/`, `.github/` and a few more (the full list is `ProjectDetails.folders`). For Swift packages it also checks each immediate target’s `Sources/<target>/Resources/` folder for icons such as `BundleIcon.png` and `AppIcon.png`. There it collects touch icons and app icons (`apple-touch-icon*.png`, `icon.png`), favicons (`favicon.ico`, `favicon-32x32.png`) and logos (`logo.png`). The one changed most recently wins, dated by its last git commit (or the file's date outside git), so an old icon left behind after a rebrand loses to the new one. Between equally recent files, an app icon beats a favicon, and a favicon beats a logo. A file that doesn't open as an image is skipped. A project without one shows a folder on a plain tile, so names still line up; **No project** shows a light bulb, with **Ideas & questions** above it and a line setting it apart from the folders. The sidebar also shows the repository's owner as a small label above the project name: the account or organization in the `origin` remote's address (`git@github.com:acme/app.git` → acme). A project without a remote shows none.

**Workspaces that remember.** **Create a new one** in Add workspace makes the folder (by default in `~/Agenticious`; **Change…** picks another place, and the choice is remembered) and saves its icon as `.agenticious/icon.png`. The sidebar shows it ahead of any other image in the folder, so a logo an agent saves there later doesn't replace it. With **Remember what agents learn (recommended)** on, it also writes:

- `AGENTS.md`: the workspace's name, what it's about, and the instructions: read `NOTES.md` before starting, update it before finishing a task or after an answer worth keeping, and keep the topic's files in the folder. Codex reads `AGENTS.md` on its own.
- `CLAUDE.md`: one line, `@AGENTS.md`, so Claude Code reads the same instructions.
- `NOTES.md`: where agents keep what they learned. It's plain text; you can read and edit it too.
- `.agenticious/history.md`: Agenticious adds a line for each task finished in the workspace, with the agent's summary. It only adds to this file where it is already there, so other folders are never written to.

A new folder isn't a git repository, so agents there work in the folder itself (no worktree). Agents start there without asking whether to trust the folder while [Trust the workspaces you add](#folder-trust)
is on. With it off, the first agent asks once; open its terminal to answer.

### Model selection

The **Model** list starts with **Default** (whatever the agent is set to use on its own), then one choice per model family that always runs that family's newest version, with the version beside it. **Use a different version…** at the bottom opens every version, grouped by family; a version picked there stays until you choose another, and the list shows it as **this version**. For Claude Code the families are Fable, Opus, Sonnet and Haiku, started with `claude --model opus` and the like, which always runs the newest Opus; the versions are the model ids Claude Code keeps in `~/.claude.json`. For Codex the families come from the models Codex lists in `~/.codex/models_cache.json` (GPT-6.2-Sol and GPT-6-Sol are both Sol), and choosing one starts the newest listed model of that family by its id. Codex refreshes that list whenever it runs, so a new Codex model shows up once a Codex version that knows it has run. If another app's older Codex rewrote the list, Agenticious uses your Codex's own list instead (see **Updates**). If one is still missing, update Codex. **New models** in **Preferences → Background refresh** (every hour by default) compares those lists with what it saw before, for the agents you use. Anything new opens a pop-up in the main window once (it waits while the Summon window or the welcome guide is open). **Use it** chooses that model's family for its agent and opens the Summon window; **Got it** closes it. The model keeps a **NEW** tag in the model list until you open that agent's list. For Claude it reads the model ids Claude Code keeps in `~/.claude.json` and reports a family's newest version when it's one it hasn't seen, such as Opus 5.6. The first check only remembers what's there.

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

Questions and plan reviews keep their own paths. Startup prompts, sandbox network prompts, and anything else Claude asks without this hook are answered in the terminal; when Claude reports one as a permission prompt, the status still reads **Permission required**. Codex has no approval hook, so its approvals stay in its terminal and show up here only if the agent calls `need_human`. Agenticious sets up the hook when an agent starts or resumes.

### Subagents

When a Claude agent starts subagents with its Agent tool, they are not listed in the sidebar: the sidebar shows one card per agent. Their work shows in the agent's own terminal. Subagents run inside their agent's process, so they have no terminal or controls of their own: pausing or ending the agent stops them, and you talk to them through the agent. When a subagent asks for permission, its card in Activity is titled with the subagent's description.

### Cleanup tasks

An agent may create a test database, another worktree, a development server or a container.
Agenticious asks the agent to register a removal command for each resource with `add_cleanup`.
Expand the cleanup list on the agent’s page to see the commands.

Review the full command under **From the agent** before you choose **Approve**. Cleanup runs on your Mac
outside the agent’s sandbox. Choose **Don't run this** to remove a command from the agent’s list. Commands saved before 1.6.0 keep their
previous behavior.

The **Cleanup** count, beside the broom in [the footer](#the-footer), includes commands awaiting approval and archived items that need a retry.
Select it to see them by workspace and task. **Approve** schedules a command for when the agent stops.
For an archived task, **Approve & run** or **Retry** runs just that item. **Discard** forgets it without
running it. Resolving the last item releases a clean, unshared worktree.
An agent’s card leaves out **Cleanup pending**
unless you turn on **Pending cleanup** in [**Appearance → Task cards**](#settings-and-the-menu-bar).

Review every command before choosing **Approve and run** across workspaces. You return to the previous page
while archived commands run in the background, including retries. Other agents’ commands wait until
they finish. The count shows how many items remain in this batch. At zero, the broom dims
unless a command failed or more items need review. Busy sessions and commands added
after approval stay out of the batch. Choose **Back** to leave Cleanup without approving anything.

**Back** and **Approve and run** stay visible as you scroll or discard items in a long list.
A spinner takes the broom’s place during cleanup, and the broom returns when the work finishes.
If Git keeps a worktree with changes, choose **Investigate…** to [review the work](#work-to-review).

If an archived worktree is already gone, Cleanup shows a warning and runs each retry in an empty
temporary folder. Commands that need the original files can still fail. Check the resource before
discarding the command.

If Docker says a container is stopped, the command inside it couldn’t run. Start the named
container in Docker, wait for the service to be ready, then review the command and choose
**Retry**. A stopped container can still hold a database you meant to remove.

For a simple `docker exec <container> …` command, Cleanup names the stopped
container beside the command. If that’s the only problem when you retry from Cleanup, the item
stays pending without another dialog. Agenticious doesn’t start the container for you.

For older commands that loop over temporary worktrees in `scratchpad/wt`
and then run `git worktree prune`, **Retry** and **Approve and run** can check whether cleanup is
already complete. When the original worktree is gone, Agenticious checks the folder and the
original repository’s worktree list. If both are clear, the item disappears without running
the command. If files or registrations remain, or the check fails, the item stays in Cleanup.

When you finish, end or archive a task with pending commands, review the full commands in the dialog.
**Mark all as finished** shows one review for the whole group.

- **Approve & finish** runs the checked commands. Unchecked commands stay in Cleanup.
- **Finish without cleanup** defers all pending commands. Previously approved commands and workspace
  commands still run. The worktree stays available for a retry.
- **Cancel** leaves the tasks open. Auto-finalize sends pending commands to Cleanup without opening a dialog.

For commands every agent in a workspace needs, right-click the workspace in the sidebar and choose **Cleanup commands…**. Enter one per line; lines starting with `#` are skipped. For example:

```sh
bin/spring stop
```

**End agent**, **Mark as finished**, **End session** and **Archive** run approved agent commands
and workspace commands after the agent stops and before worktree removal. Each command gets
two minutes in a login shell in the agent’s working directory. The shell receives
`AGENTICIOUS_WORKTREE`, `AGENTICIOUS_BRANCH`, `AGENTICIOUS_DIRECTORY`, `AGENTICIOUS_PROJECT`
and `AGENTICIOUS_SESSION`. **Retry archive cleanup** retries failed commands and runs workspace
commands again, so make them safe to repeat.

### Work to review

When Git refuses to remove a worktree with changed or untracked files,
Agenticious keeps the folder. Choose **Investigate…** in the warning to see the branch,
folder and counts. **Show in Finder** lets you look through the files yourself.

To check projects independently of cleanup, go to **Settings → Preferences → Background refresh
→ Work to review**. Choose **Refresh** for a single check or set an interval of six hours, one day
or one week. The default is **Only when I press Refresh**. Scheduled checks run while Agenticious
is in front and catch up when you return. Open **Work to review** in [the footer](#the-footer)
when there are findings, or **View results** in Preferences. Refresh after saving or publishing your work.

The check covers the main checkout and registered Git worktrees of saved workspaces and projects
in your queue or History. It skips checkouts used by queued, running or archiving agents.
It counts staged and unstaged files, untracked items and commits on the checked-out branch
that don’t appear on any local remote-tracking branch. Git can group an untracked folder as one item.
Remote records may be stale. Repositories without remote-tracking branches get file checks only.
A finding can be intentional work in progress. The check starts no agents and performs no cleanup.

To get a second opinion, choose a coding agent and select **Start investigation** on the relevant
folder. The agent inspects that checkout and suggests what to keep and how to preserve it.
Claude Code starts in plan mode and Codex in read-only mode. [Review access requests](SECURITY.md#reviewing-commands-and-attachments)
before granting permissions. Archiving an investigation skips workspace cleanup commands and leaves
the checkout in place.

### Ended tasks

Agents report **Ended** with the `end` tool when you cancel work, ask them to stop, or hand it to another session. This clears Needs you while retaining the reason and unfinished steps; it does not claim success or archive resources. Clear final stop-and-handoff messages are also recognized from provider completion notifications for older sessions. Questions, conditional suggestions, and ordinary pauses are not treated as endings. For an already-stale session, right-click its card and choose **Mark as ended**. Archive remains the action that stops processes and cleans up resources. A new plan or resumed session can start work again.

## Ongoing sessions

In **Settings → Task presets**, edit a preset and choose **Task** for a job with a clear finish or **Ongoing**
to work together over multiple turns.

Only an ongoing conversation becomes **Ready**. You can follow up whenever you like.
A task keeps its goal across replies.

- If steps remain open or no plan was reported, the [stop hook](#how-it-knows-what-the-agent-is-doing)
  can ask the agent to continue twice. Completing more steps or sending new instructions resets that limit.
  Each continuation can use more of your provider allowance.
- **Needs you** shows a required question, a blocked step or the reason the agent stopped short.
  Read its last reply and give direction in Activity. Optional questions can appear while the agent works.
- **Waiting** means background work or a scheduled wakeup is pending. **Permission required** keeps its own controls.
- A cancelled turn shows **Interrupted**. Other turn errors show **Failed**. If the terminal is still running,
  send a new message to retry. Otherwise choose **Resume**. Sign-in prompts have [separate instructions](#signing-in-again).
- Open steps keep a task from becoming **Done**, even if the agent reports completion early.
  Cancelling the task or handing it off uses [Ended](#ended-tasks).

The three ongoing starters have different instructions.

- **Chat** researches a question or talks through an idea. It waits for an explicit request before changing code.
- **Iterate** implements a change without requiring a ticket, runs relevant checks and waits for feedback.
  Work stays local until you ask to publish. When working on your open pull request, the agent pushes each completed iteration.
- **Prototype** asks for a quick local experiment. It skips test writing, checks, commits, pushes and pull requests
  unless requested. These are instructions to the agent. Project and provider rules can still apply.

For a git project, check **Own worktree** for an isolated copy or turn it off to work in the current checkout.
Choose **Start session**. In **Conversation**, use **Show tool calls** to show or hide what the agent did
(off by default). A step plan
is optional. When the agent replies, the session stays open for your next message, even if all steps are done.
**End session** stops the agent, saves the conversation in History and runs cleanup. Worktrees with uncommitted
changes are preserved.

## Publishing a release

Before building, set `CFBundleShortVersionString` and increment `CFBundleVersion` in `Resources/Info.plist`.
Match the plugin version in `streamdeck/build.js`, `streamdeck/package.json` and `streamdeck/package-lock.json`.

Run `script/release` on an Apple silicon Mac with Xcode installed. It builds an optimized app,
verifies its ad-hoc signature, builds and tests the Stream Deck plugin (it needs Node.js and npm), and writes
`Agenticious-macOS-arm64.zip`, `Agenticious.streamDeckPlugin`, `appcast.xml` and `SHA256SUMS.txt` to `.build/release/`.
Feed generation uses the Sparkle signing key under the `agenticious` account in the login Keychain.
Upload all four files to the versioned GitHub Release. No Apple Developer membership is required.

GitHub Pages serves `docs/` from `main` independently of app releases. Compare the new tag with the
[latest published release](https://github.com/matiasasis/agenticious/releases/latest). Move only the changes
in that tag from unreleased notes into the README and site’s released features. Verify the version, app and
plugin links on the [download page](https://matiasasis.github.io/agenticious/) after publication.

## Earlier releases

<details>
<summary>Highlights from 1.1.0 through 1.19.0</summary>

### What's new in 1.19.0

- **Tell sessions apart at a glance.** A lime speech bubble means **Ready**, a green checkmark means
  **Done** and a gray square means **Ended**. Each [status icon](#status-icons) stays visible even when you hide the text.
- **Compare [images in agent replies](#images-in-agent-replies).** Click a local image for Quick Look
  or right-click to copy it, save it or show it in Finder.
- **Arrange your [workspaces](#navigation-and-menu-bar).** Drag them in the sidebar or right-click to move them up or down.
  Summon follows the same order.
- **[Type a reply](#replies-and-attachments) as soon as you open an agent.** Click its card on Home or in the sidebar.
  A colored outline shows where you can type.

### What's new in 1.18.0

- **Spot the open agent.** A small triangle on the [selected sidebar card](#navigation-and-menu-bar)
  points to the open pane. Both the triangle and the pane’s edge match the agent’s status color.
- **Page through workspaces.** The sidebar now scrolls without a scroll bar. Click the arrows at
  the faded edges to move up or down, or scroll with your mouse wheel or trackpad.

### What's new in 1.17.0

- **Recover interrupted work in one click.** After a crash or update, choose
  [Resume all interrupted](#resume-all-interrupted) in the sidebar. It reopens eligible sessions
  across workspaces and leaves paused and ended agents alone.
- **Give runs names you’ll recognize.** Agents suggest [short titles](#run-titles) from your
  opening request. Double-click a title to change it, or right-click a card and choose **Rename**.
  Search History by title, preset or original request.

### What's new in 1.16.1

- **Codex browser updates are easier to read.** In [Activity and Conversation](#activity-and-terminal), a globe
  marks the browser update. Other short status updates use an info icon. **Copy reply** keeps the status text
  without the surrounding markup.

### What's new in 1.16.0

- **Sign in again when an agent loses access.** When Claude Code or Codex reports a sign-in failure, the agent moves to
  **Needs you** and shows [how to sign in again](#signing-in-again). Queued messages stay in place.
- **Open files and links from Codex replies.** Click a filename to show it in Finder or a web address to open it in your
  browser. [Copy reply](#activity-and-terminal) includes the full path or address.
- **Scroll back without missing a prompt.** Agenticious keeps checking the live [terminal](#activity-and-terminal)
  for startup prompts while you read earlier output.

### What's new in 1.15.1

- **BlackFox is much darker, with more contrast.** Backgrounds are near black in the app and its terminals, text is brighter and the
  mint, blue and red accents are deeper. Choose it in [Settings → Preferences → Appearance](#theme).
- **Queued messages no longer hide the end of the conversation.** If you’re at the end, it stays in view as the
  [queue](#queued-messages) opens and grows. If you scrolled up to read, the conversation keeps your place, also when new messages arrive.
  See [Follow latest](#activity-and-terminal).

### What's new in 1.15.0

- **What the agent does sits in blocks.** Each command, file or search has its own block between the agent’s messages. In the **Code**
  [conversation style](#conversation-style), commands and file changes start open, with up to 10 lines of the command and what it printed below.
- **Show tool calls works for every agent.** One setting now covers tasks and ongoing sessions, with any preset. It’s off until you turn it on, so
  **Activity** also starts with only messages. Find it above each conversation and in **Settings → Preferences → Appearance**.
- **Shorter agent cards.** Cards in the sidebar and on Home no longer show **Cleanup pending** unless you turn on
  **Pending cleanup** in [**Appearance → Task cards**](#settings-and-the-menu-bar). The broom in
  [the footer](#the-footer) still counts the commands to review.

### What's new in 1.14.0

- **A footer along the bottom of the window.** [History, Cleanup and Work to review](#the-footer) are now small icons there,
  on every screen, which leaves more room for agents in the sidebar. Rest the pointer on an icon to see its name and what’s waiting.
- **A broom for Cleanup.** It is always in the footer: orange with a number when commands need review, dimmed when there are none.
- **Your messages are back on the right**, in a bubble as wide as what you typed. The agent’s replies stay on the left. See [Activity](#activity-and-terminal).
- **Conversation shows only messages at first.** Turn on **Show tool calls** to see the commands and other actions too. If you already
  changed that setting, the app keeps your choice.

### What's new in 1.13.0

- **Queue messages while the agent works.** Press **Return** and your message waits [above the reply box](#queued-messages).
  It goes out when the agent’s turn ends. Edit it, delete it or choose **Send now**.
- **Pick a theme.** Choose **Agenticious** or **BlackFox** in [Settings → Preferences → Appearance](#theme).
- **A cleaner conversation.** In [Activity and Conversation](#activity-and-terminal), the agent’s replies read as plain
  text. Your messages stand out in a dark box as you typed them.
- **Your messages show only your words.** Images you attached appear as thumbnails under the text and files by name,
  in place of the instructions and paths Agenticious sends the agent. See [Activity](#activity-and-terminal).
- **One line for each thing the agent does.** Click a line for the details. Failures open by themselves.
- **A Code style for software work.** It shows the start of each command, what it printed and the lines changed in each file.
  Turn it on in [Settings → Preferences → Appearance](#conversation-style).
- **Tool calls show from the start** in Conversation. Turn off **Show tool calls** to see only messages; the app remembers your choice.
- **New messages appear sooner**, usually in under a second.

### What's new in 1.12.1

- **Only your messages appear under You.** Skill instructions and other text the agent loads for itself
  no longer look like messages from you in [Activity or Conversation](#activity-and-terminal).
- **Messages sent while Claude is working** now appear as you typed them.
- **Images in Codex messages** no longer add tags or the starting prompt to your text.

### What's new in 1.12.0

- **See your follow-ups in Activity.** After you choose **Continue** on a **Done** task, the message
  you send appears under **You** in [Activity](#activity-and-terminal), alongside the agent’s replies.
- **Shorter step cards.** Task step cards take less room, so more of Activity stays in view.
  Click a card to read its full title and note.
- **Context compacted divider.** When Claude or Codex summarizes a long conversation, Activity marks
  the spot with a divider instead of showing the summary as a message from you. Click it to read Claude’s summary.
- **Send answer stays in view.** On a long question card, the options scroll inside the card while
  **Send answer** stays at the bottom. The card grows with your window and Text size.

### What's new in 1.11.0

- **Find unfinished work.** Use [Work to review](#work-to-review) in Background refresh to check idle Git
  worktrees for changed files and local commits. Checks are manual by default. If cleanup leaves a
  worktree behind, choose **Investigate…** to inspect it or ask an agent what to keep.
- **Follow cleanup as it runs.** A spinner shows when cleanup is active. **Back** and
  **Approve and run** stay visible as you scroll. Review every command before approving across workspaces.
- **Resolve stuck retries.** [Cleanup](#cleanup-tasks) identifies stopped Docker containers and
  checks whether certain older worktree cleanup commands have already finished.
- **Preview pasted images.** Screenshots in Task input and replies now line up with the message text.

### What's new in 1.10.0

- **Approve cleanup across workspaces.** Review the commands in **Cleanup** and choose **Approve all**
  to return to the previous page. Archived commands run in the background, including retries.
  Other agents’ commands run when they finish.
- **Track progress in the sidebar.** The orange fill shrinks as the count drops to zero. The button
  disappears when the list is clear. Failed commands stay available to retry or discard.
- **Retry after a worktree is gone.** Cleanup warns you and runs each retry in an empty temporary
  folder. Commands that need the original files can still fail.

### What's new in 1.9.0

- **Review cleanup when you finish a task.** Choose which pending commands to run. Find deferred commands
  and failed attempts in **Cleanup** in the sidebar, where you can approve, retry or discard them individually.
  Previously approved commands and workspace commands still run when you finish.
- **Return now starts the agent in Summon.** Use **Shift + Return** for a new line. The **+** button
  attaches files by path, just like in replies. **⌘Return** still works.
- **Questions are easier to follow.** They appear in larger text above the reply box. In ongoing sessions,
  **Conversation** keeps each question above your answer even when tool calls are hidden.
- **Customize the agent name on cards.** Choose **Badge with logo**, **Plain text** or **Hidden** in
  **Settings → Preferences → Appearance → Task cards**.
- **Working** dots animate on Home and sidebar cards. With Reduce Motion on, the dots stay still.
  **Resume** stays on the right of sidebar cards even when there’s no branch to show.
- **Settings** moved to the gear beside **Providers** in the top bar. You can still press **⌘,**.

### What's new in 1.8.0

- **Ready** means an ongoing session has replied and you can follow up whenever you like.
  Before 1.8.0 this said **Your turn**. One-off tasks kept that label until 1.20.0. **Needs you** and
  **Permission required** still mean the agent is blocked. Working defaults to purple and Ready to soft gray.
- **Status colors** in **Settings → Preferences → Appearance** lets you select a status and
  preview a swatch or a custom color on a task card. Changes apply across the app and persist on this Mac.
  **Restore defaults** resets all status colors without changing card layouts, sorting or notifications.
- **Workspaces you add are trusted.** Agents start straight away instead of stopping to ask whether you trust
  the folder. Add workspace says so. Turn it off with **Trust the workspaces you add (recommended)** in the
  welcome guide or **Settings → Preferences → General**. See [folder trust](#folder-trust).
- **Pasted images no longer stop Claude Code at start-up.** A new agent could wait at **Starting** until you
  allowed its images folder in the terminal.
- **A folder question shows as Needs you.** If Claude Code or Codex still asks about a folder, the agent says so
  instead of sitting at **Starting**.
- **Install an update once your agents finish.** When **Settings → Updates** finds a new Agenticious, choose
  **Install when agents finish**. It downloads in the background, then restarts to install and opens again
  by itself once no agent is working. **Install now…** restarts right away. This applies to updates after 1.8.0;
  updating from 1.7.0 still restarts right away.
- **Messages open in Agenticious's own window.** When the app has something to tell you, such as an archive that
  left cleanup behind or an agent that couldn't start, the message has a short title and one paragraph for each
  point. You can select and copy the text, and a long error scrolls instead of growing past the screen. The
  questions before deleting a preset or shortcut, or disconnecting a server, look the same. All of them follow
  your [text size](#text-size). Before 1.8.0 these were macOS alerts.

### What's new in 1.7.0

- **Customize task cards.** Pick Regular or Compact for Home and the sidebar separately.
  Preview which details to show in [Appearance](#settings-and-the-menu-bar).
- **Read long descriptions on demand.** Open an agent to see a two-line preview.
  Choose **Show more** to read the rest and **Show less** to collapse it.
- **Hide and restore presets** in [Task presets](#task-presets-and-skills). Unchecking a preset
  in the welcome guide now hides it and keeps your settings.
- **Auto-finalize** can archive completed tasks and run [cleanup](#cleanup-tasks) automatically.
  It’s off by default. Enable it for individual [Task presets](#task-presets-and-skills).
- **Settings → Updates** now checks [Oh My Zsh](#updates) when your login shell loads it.
  Choose **Update** to install the new version for future shells.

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
- **Mark as finished** now sits on the right of completed tasks in the sidebar.
- If the saved agent list is damaged, Agenticious sets it aside so you can keep working.

### What's new in 1.5.1

- **Connection recovery.** If Agenticious can't listen for its agents (for example while another copy of
  the app is still closing), the Control Room shows a warning and the app keeps trying until it can. Before, plans
  and finished turns were silently lost, so cards could stay on "Waiting for plan…" after the agent had replied.
- A Codex agent that has finished its turn now shows **Your turn**, even if its finished notice never arrived.

### What's new in 1.5.0

- **Ongoing sessions** let you keep working with the same agent until you end the session.
  Edit Chat, Iterate or Prototype in **Settings → Task presets**, or choose **Ongoing** for any preset.
- **Continue a completed task** in the same conversation before marking it as finished.
- **Images in replies.** Paste a screenshot or copied image into Activity with **⌘V**.
  The file picker and context ring arrived in [1.6.0](https://github.com/matiasasis/agenticious/releases/tag/v1.6.0).
- **Shortcuts for any setup**: **Settings → Shortcuts** gives a key combination a project, a preset, an agent, a
  model and thinking effort. Each project remembers its last preset.
- **All updates in one place**: **Settings → Updates** checks Agenticious, Claude Code and Codex, and the globe in the
  top right shows how many are available.
- **Claude Code and Codex updates, like the app's**: Agenticious checks them every 6 hours, also in the background. A
  new version shows a card in the sidebar with **Update** and **Later**, and a notification that opens
  **Settings → Updates**.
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

</details>

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md) for bug reports, ideas and pull requests.
When changing a feature, follow the [documentation checklist](CONTRIBUTING.md#documentation-checklist).
This repository includes the [update-agenticious-docs skill](.agents/skills/update-agenticious-docs/SKILL.md)
for feature changes, documentation audits and releases.
Report security problems privately as described in [SECURITY.md](SECURITY.md).
Agenticious is released under the [MIT License](LICENSE).

Keep screenshots and UI captures outside the repository, including temporary files used for reviews.
Only app assets and reusable artwork belong in the source tree.
