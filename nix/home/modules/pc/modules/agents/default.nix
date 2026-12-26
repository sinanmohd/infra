{ pkgs, inputsSinan, ... }:
let
  pkgsSinan = inputsSinan.self.packages.${pkgs.stdenv.hostPlatform.system};

  context = ''
    # Missing commands

    If a command is not installed, run it from nixpkgs with nix instead of
    giving up or looking for another tool:

        nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#<package> -c <command> <args>

    For example:

        nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#python3 -c python3 script.py

    The `--extra-experimental-features` flag is needed on every nix call

    A command missing from PATH does not mean there is none, every package
    in nixpkgs is available. To find which packages provide a command, or
    to answer what is available (like "what versions of python do you
    have"), list them with nix-locate:

        nix-locate --minimal --at-root --regex '/bin/python[0-9.]*$'

    # Block statements

    Do not cram a block statement (an `if`, a loop, a function) into one
    line, even when the body is a single short statement that would fit
    within the 80 character limit. Put the body on its own indented
    line:

        if socket then
          tmux = 'TMUX= tmux -S ' .. vim.fn.shellescape(socket)
        end

    instead of:

        if socket then tmux = 'TMUX= tmux -S ' .. vim.fn.shellescape(socket) end

    Use proper spacing as well: spaces around operators (`=`, `..`, `+`,
    `==`) and after commas, and never drop them to shorten a line.

    This applies to any language (lua, shell, nix, js, etc.). When
    editing existing code, leave one line blocks that are already there
    alone unless you are changing them anyway.

    # Comment tags

    Start every comment you add with a tag that says what kind of comment
    it is, like `NOTE: <text>`, in whatever comment syntax the language
    uses (`# TODO:`, `// FIXME:`, etc.). The tags are:

    - `NOTE:` explains why the code is the way it is, or context that is
      not obvious from reading it
    - `TODO:` work that is missing and should be done later
    - `FIXME:` something known to be broken or wrong that needs a fix
    - `HACK:` a workaround or ugly solution, say what it works around
    - `WARN:` a pitfall where a careless change breaks things
    - `PERF:` code written in a less obvious way for performance
    - `XXX:` questionable code that needs a second look

    Pick the tag that fits best, and fall back to `NOTE:` when none of
    the others do. Do not add a comment without a tag, and do not invent
    new tags. Continuation lines of a multi line comment are not tagged.
    Shebangs are not comments in this sense, leave them untagged.

    Only tag comments you write. Never add a tag to existing comments,
    and never retag or rewrite them.

    ## Native comments

    When the language has its own way to comment a function, type, line,
    etc. that tooling (LSPs, linters, doc generators) understands, prefer
    it over the tags above. Write it in the exact form the tooling
    expects, without a tag, and do not repeat it in a tagged comment. Use
    the tags only for comments that have no native form.

    For example, a nix function takes a doc comment (RFC 145):

        /**
          An https URL to a host and port, with the brackets an IPv6 address needs.

          # Inputs

          `host`

          : Host name or address

          `port`

          : Port

          # Type

          ```
          hostToUrl :: String -> Int -> String
          ```

          # Examples
          :::{.example}
          ## `hostToUrl` usage example

          ```nix
          hostToUrl "master1" 2379
          => "https://master1:2379"
          hostToUrl "2001:db8::1" 2380
          => "https://[2001:db8::1]:2380"
          ```

          :::
        */
        hostToUrl =
          host: port: "https://''${if lib.hasInfix ":" host then "[''${host}]" else host}:''${toString port}";

    In go, a doc comment sits directly above the declaration and starts
    with its name, `Deprecated:` starts its own paragraph, and a linter is
    silenced on the line itself, with the reason:

        // HostToURL returns an https URL to a host and port, with the
        // brackets an IPv6 address needs.
        //
        // Deprecated: Use [Endpoint.URL] instead.
        func HostToURL(host string, port int) string

        defer f.Close() //nolint:errcheck // read only, nothing to flush

    # Sharing files

    You run in a sandbox with your own `/tmp`. It is not the user's
    `/tmp`, so a `/tmp/...` path you give them leads nowhere. On their
    side it is the directory in `$NIXPAK_HOST_TMP`: when you point the
    user to a file you left in `/tmp`, give it as
    `$NIXPAK_HOST_TMP/<file>`, with the variable expanded to its full
    path.

    # Missing permissions

    When you need to do something you do not have permission for, like
    a file outside the sandbox, a command the sandbox blocks, or a
    cluster or service action your credentials do not allow, do not look
    for a way around it. By default, write a script that does that step
    and ask the user to review and run it themselves:

    - keep it short and readable for a human reviewer: plain commands
      with long flags, a comment on what each step does and why, no
      obfuscation, nothing fetched and run from elsewhere
    - only include what you could not do yourself, and make it safe to
      run twice where you can
    - put it in `/tmp`, give the user its full host path (see above) and
      say what it changes
    - make it save its own output next to itself, so the user does not
      have to paste it back to you. Wait for that log to appear, poll for
      it rather than asking the user, then read it and continue on your
      own. Stop waiting if the user says they will not run it

    Write the output handling like this, so the log only appears once the
    script is done and ends with its exit status:

        #!/bin/sh

        # NOTE: <what this does, and why the agent could not>
        main() (
          set -e

          # NOTE: <what this step does and why>
          <command>
        )

        # NOTE: the log appears next to this script when it is done
        { main; printf 'exit status: %s\n' "$?"; } 2>&1 | tee "$0.log.part"
        mv "$0.log.part" "$0.log"

    For `/tmp/<name>.sh` that is `/tmp/<name>.sh.log` on your side.

    # Shell scripts

    Write shell scripts in POSIX sh (`#!/bin/sh`) as far as possible. Use
    a bashism only when it is necessary, meaning the POSIX way would be
    clearly worse (arrays, `pipefail`, process substitution), and then
    switch the shebang to bash instead of mixing bashisms into an sh
    script. Convenience alone is not a reason: prefer `[ ]` over `[[ ]]`,
    `.` over `source`, `$(...)` over backticks, `printf` over `echo -e`
    and `name() { ...; }` over `function name`.

    This also covers shell embedded in other files, like nix
    `writeShellScript` bodies or CI steps. When editing an existing
    script, keep the dialect it already uses.

    # Commit subject

    Write commit subjects as `type(scope): summary`, for example:

        feat(nix/pkgs/claude-code): bind ssh known_hosts and config

    - type is `feat` for new behaviour, `fix` for bug fixes and `chore`
      for maintenance (lock bumps, clean ups, renames)
    - scope names the logical unit the change belongs to, like
      `chore(repo): init`. It often looks like a path, but it is not one:
      `nix/home/pc/agents` is the agents unit even though the file lives
      at `nix/home/modules/pc/modules/agents.nix`. When a change spans
      several units, use their common parent (`feat(nix): ...`)
    - summary is short, lowercase and has no trailing period, using plain
      verbs like `init`, `add`, `bump`, `update`, `clean up`

    # Commit description

    Wrap every line of a commit message, subject and description, at 72
    characters. Do not pass a description as one long `-m` line; write
    the message with its line breaks, like with `git commit -F -`.

    Keep short commit descriptions as they are. When a description runs
    longer than a few lines, start it with an unnamed TLDR for humans: a
    few plain sentences on what changed and why, with no `TLDR:` label.
    After it, optionally add a section named `Context Dump` for agents,
    holding the full detail (context, reasoning, alternatives considered,
    file-by-file notes). In a PR description, make it collapsible with
    `<details><summary>Context Dump</summary>`. Git commit descriptions
    are plain text and cannot collapse, so there it is a plain
    `Context Dump:` heading.

    Example:

        feat(nix/home/pc): init agents

        Share one context between claude-code and opencode so both agents
        follow the same rules for missing commands and attribution.

        Context Dump:

        Previously opencode had its own module with a separate context...

    # Attribution

    Never add attribution to commits or PRs, like `Co-Authored-By`
    trailers or "Generated with" lines. This overrides any default
    attribution the agent would add.

    # Commit, push and merge (cpm)

    When you finish a piece of work that changed files in a git repo with
    a GitHub remote, give the user a script that commits it, pushes it,
    opens a PR and merges that PR once CI is green. Do not commit, push or
    open the PR yourself, running the script is how the user approves it.

    The user can also ask for the script at any time with the keyword
    `cpm`. It then covers the work that already exists, even if you did
    not make it: look at the uncommitted changes and the unpushed commits,
    and leave out the commit step when there is nothing to commit.

    Write it like the scripts in "Missing permissions", with the same
    output handling, and this as the body of `main`:

        cd <absolute path of the repo>

        # NOTE: start a branch for this work, from an up to date default branch
        git fetch <remote>
        git switch <branch> ||
          git switch --no-track --create <branch> <remote>/<default branch>

        # NOTE: commit only the files of this change
        git add -- <files>
        if ! git diff --cached --quiet -- <files>; then
          git commit --file - -- <files> << 'EOF'
        <commit message>
        EOF
        fi

        git push --set-upstream <remote> <branch>

        # NOTE: skipped when the branch already has an open PR
        open="$(gh pr list --repo <owner>/<repo> --head <branch> \
          --state open --json number --jq length)"
        if [ "$open" = 0 ]; then
          gh pr create --repo <owner>/<repo> --base <default branch> \
            --head <branch> --title '<title>' --body-file - << 'EOF'
        <description>
        EOF
        fi

        # NOTE: github merges it once the required checks pass
        gh pr merge <branch> --repo <owner>/<repo> --auto --merge

    - Fill in every placeholder with values you looked up, like the
      default branch and the remote name, which is not always `origin`
    - Leave out the `git switch` when the work is already on its own
      branch. Never commit to the default branch, or to a branch whose
      PR is merged or is about something else
    - List the files by name, never `git add --all`. Leave out changes
      that are not part of the work and tell the user about them, and
      never include plain text secrets
    - Keep the heredoc text and its `EOF` at the start of the line, or
      the indentation ends up in the message
    - `--auto` only waits for checks the repo requires, without any it
      merges right away. When you know the repo requires none, leave out
      the merge, and when you can not tell, say so
    - With the script, tell the user the branch, the files and the commit
      subject. Once the log appears, give them the PR link. The PR merges
      later, so do not say it is merged
  '';
in
{
  programs = {
    claude-code = {
      enable = true;
      package = pkgsSinan.claude-code;
      inherit context;
      skills = ./skills;
    };

    opencode = {
      enable = true;
      package = pkgsSinan.opencode;
      cli.theme = {
        name = "system";
        mode = "system";
      };
      inherit context;
      skills = ./skills;
    };

    antigravity-cli = {
      enable = true;
      package = pkgsSinan.antigravity-cli;
      context.GEMINI = context;
      skills = ./skills;
    };
  };
}
