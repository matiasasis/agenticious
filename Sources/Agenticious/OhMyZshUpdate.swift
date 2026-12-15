import Foundation

struct OhMyZshUpdate: Equatable {
    let directory: String
    let installed: String
    let latest: String

    var available: Bool { installed != latest }

    enum Failure: LocalizedError {
        case check, changed, install, verification

        var errorDescription: String? {
            switch self {
            case .check: "Couldn’t check Oh My Zsh. Try again or run omz update in Terminal."
            case .changed: "Oh My Zsh changed. Check for updates again."
            case .install: "Couldn’t update Oh My Zsh. Try omz update in Terminal."
            case .verification: "Couldn’t verify the update. Check for updates again."
            }
        }
    }

    private static let home = FileManager.default.homeDirectoryForCurrentUser.path

    private static let locate = """
    (( $+functions[omz] )) && [[ -f "$ZSH/oh-my-zsh.sh" && -f "$ZSH/tools/upgrade.sh" ]] || exit 2
    builtin cd -q -- "$ZSH" && [[ -e .git ]] || exit 3
    export GIT_TERMINAL_PROMPT=0
    branch=$(command git config --local oh-my-zsh.branch) || branch=master
    [[ $(command git symbolic-ref --short HEAD) == "$branch" ]] || exit 3
    installed=$(command git rev-parse HEAD) || exit 3
    zstyle -s ':omz:update' cooldown days || days=0
    [[ $days == <-> ]] || days=0
    """

    private static func isRevision(_ value: String) -> Bool {
        value.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil
    }

    static func check(run: ProviderInstallation.Run = DiagnosticCommand.runScript) throws -> Self? {
        let script = locate + """

        remote=$(command git config --local oh-my-zsh.remote) || remote=origin
        ref=$(command git ls-remote --exit-code --refs -- "$remote" "refs/heads/$branch") || exit 3
        latest=${ref%%[[:space:]]*}
        if [[ $latest != "$installed" ]]; then
          if ! command git cat-file -e "$latest" 2>/dev/null; then
            command git fetch --quiet --no-write-fetch-head --no-tags --refmap= -- "$remote" "$latest" || exit 3
          fi
          if (( days > 0 )); then
            zmodload zsh/datetime
            latest=$(command git log --first-parent -1 --until="@$(( EPOCHSECONDS - days * 86400 ))" --format=%H "$latest") || exit 3
          fi
          if [[ -z $latest ]] || command git merge-base --is-ancestor "$latest" "$installed"; then
            latest=$installed
          fi
          command git merge-base --is-ancestor "$installed" "$latest" || exit 3
        fi
        print -rl -- "${PWD:A}" "$installed" "$latest"
        """
        let result = run(script, home, 35)
        if result.exitCode == 2 { return nil }
        let lines = result.output.split(whereSeparator: \.isNewline).suffix(3).map(String.init)
        guard result.failure == nil, result.exitCode == 0, lines.count == 3, lines[0].hasPrefix("/"),
              lines.dropFirst().allSatisfy(isRevision)
        else { throw Failure.check }
        return Self(directory: lines[0], installed: lines[1], latest: lines[2])
    }

    func install(run: ProviderInstallation.Run = DiagnosticCommand.runScript) throws -> Self {
        let path = directory.replacingOccurrences(of: "'", with: "'\\''")
        let script = Self.locate + """

        [[ "${PWD:A}" == '\(path)' && "$installed" == '\(installed)' ]] || exit 3
        command git diff --quiet HEAD -- || exit 3
        ZSH="$PWD" /bin/zsh -f "$PWD/tools/upgrade.sh" -v silent -c "$days" || exit 4
        command git merge-base --is-ancestor '\(latest)' HEAD || exit 5
        command git rev-parse HEAD
        """
        let result = run(script, Self.home, 600)
        guard result.failure == nil else { throw Failure.install }
        switch result.exitCode {
        case 0:
            guard let revision = result.output.split(whereSeparator: \.isNewline).last.map(String.init),
                  Self.isRevision(revision) else { throw Failure.verification }
            return Self(directory: directory, installed: revision, latest: revision)
        case 2, 3: throw Failure.changed
        case 5: throw Failure.verification
        default: throw Failure.install
        }
    }
}
