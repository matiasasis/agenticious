# Security policy

## Supported versions

Only the [latest release](https://github.com/matiasasis/agenticious/releases/latest) receives security fixes.
Open **Settings → Updates** and choose **Check for updates**. The installed version appears
beside Agenticious at the top of the sidebar.

## Reviewing commands and attachments

Review each new cleanup command under **From the agent** before choosing **Approve**.
These commands run on your Mac outside the agent’s sandbox when you archive the session.
Workspace commands and commands saved before 1.6.0 can run without this approval.
See [Cleanup tasks](README.md#cleanup-tasks) for how to remove or retry a command.

**Unreleased** · Review pending commands from **Cleanup** or when finishing. Trusting a workspace
does not authorize the agent’s cleanup commands. You can defer them and review them after archiving.

**Unreleased** · Automatic cleanup uses fixed operations for session-owned child processes,
dedicated Docker containers (including disposable test databases) and worktrees. Only label containers
that the session may remove. Never label a shared database or a long-lived service for disposal.
[See the ownership checks](README.md#cleanup-tasks).

The **+** button shares local file paths with the agent. Pasted images are saved in the session
folder when sent. Check attachments for sensitive information before sending them or including
them in a report.

## Reporting a vulnerability

Please don't open a public issue for security problems.
Report them privately through
[GitHub's private vulnerability reporting](https://github.com/matiasasis/agenticious/security/advisories/new)
instead.

Include what you found, how to reproduce it, and which version you were running.
You'll get a reply as soon as possible, and credit in the advisory once a fix ships, if you'd like it.

Agenticious runs Claude Code and Codex on your machine with your own credentials, so reports about
an agent escaping its worktree, leaking tokens, or running commands you didn't approve are especially welcome.
