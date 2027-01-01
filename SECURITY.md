# Security policy

## Supported versions

Only the [latest release](https://github.com/matiasasis/agenticious/releases/latest) receives security fixes.
Open **Settings → Updates** and choose **Check for updates**. The installed version appears
beside Agenticious at the top of the sidebar.

## Workspace and provider settings

With [workspace trust](README.md#folder-trust) enabled, Agenticious records trust for added
folders in the coding agent’s settings. Only add folders you trust. Turn this off in
**Settings → Preferences → General** to handle new trust prompts yourself.

In [Manage providers](README.md#provider-diagnostics), check the selected folder and server
before confirming **Disconnect**. This removes saved configuration. Shared or user-level
settings can affect several projects.

**Unreleased** — A [task continuation](README.md#ongoing-sessions) can run more agent work under the
session’s existing permissions and consume provider usage. Review the Codex Stop command in `/hooks`.
It uses the system curl to post the hook payload over the private Agenticious socket. Leave it untrusted
to skip automatic continuation in Codex. Agenticious never grants trust to the hook.

## Reviewing commands and attachments

Review each new cleanup command under **From the agent** before choosing **Approve**.
These commands run on your Mac outside the agent’s sandbox when you archive the session.
Workspace commands and commands saved before 1.6.0 can run without this approval.
See [Cleanup tasks](README.md#cleanup-tasks) for how to remove or retry a command.

Review pending commands from **Cleanup** or when finishing. Trusting a workspace
does not authorize the agent’s cleanup commands. You can defer them and review them after archiving.

**Approve and run** includes retries across workspaces.
Check every command first.
For a removed worktree, Cleanup uses an empty temporary folder. Commands still have access to your
Mac, including files outside that folder.

For recognized cleanup loops over temporary Git worktrees, a retry after the
original worktree is removed checks the target folder and reads the repository’s worktree list.
This check neither removes files nor prunes Git registrations. It clears the item only when
both checks confirm the targets are gone.

[Work to review](README.md#work-to-review) runs local Git checks across known
projects and their registered worktrees. Enable scheduled checks only for trusted repositories.
**Investigate…** opens the findings. **Start investigation** runs your selected provider in that
folder, where it can read files, including untracked ones, and send content to its service.
Claude Code starts in plan mode and Codex in read-only mode. Review tool and permission requests,
especially for files that could contain secrets. The scan itself never launches an agent.

The **+** button shares local file paths with the agent. Pasted images are saved in the session
folder when sent. Check attachments for sensitive information before sending them or including
them in a report.

[Images in agent replies](README.md#images-in-agent-replies) can display local
files outside the workspace. Check what is visible before sharing your screen. Previews read the
file at its current path, so a replacement can change what appears in an old conversation.
Agenticious does not fetch remote Markdown images.

Recent task inputs are saved locally by project and preset. Use **Remove from recent** to
forget an input in Summon. The provider’s own conversation logs are separate. Screenshots
from `--snapshot-dir` can include visible task text, file paths and terminal output. Inspect
captures before sharing them.

## Reporting a vulnerability

Please don't open a public issue for security problems.
Report them privately through
[GitHub's private vulnerability reporting](https://github.com/matiasasis/agenticious/security/advisories/new)
instead.

Include what you found, how to reproduce it, and which version you were running.
You'll get a reply as soon as possible, and credit in the advisory once a fix ships, if you'd like it.

Agenticious runs Claude Code and Codex on your machine with your own credentials, so reports about
an agent escaping its worktree, leaking tokens, or running commands you didn't approve are especially welcome.
