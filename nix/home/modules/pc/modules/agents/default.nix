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
    - put it in `$NIXPAK_HOST_TMP/<name>.sh`, make it executable and say
      what it changes
    - give the user a `wrap` command to run it with, see below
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

    The log is then `$NIXPAK_HOST_TMP/<name>.sh.log`. That directory is
    `/tmp` on your side, so write the script and read the log there.

    ## Run it with wrap

    `wrap` runs the script in a sandbox that starts with no network, an
    empty home and few environment variables. Give the user the full
    command, with the variable expanded and as few permissions as the
    script needs:

        wrap -p -w $NIXPAK_HOST_TMP $NIXPAK_HOST_TMP/<name>.sh

    `-p` keeps the current directory out, it is writable without it. `-w`
    on `$NIXPAK_HOST_TMP` is for the script and its log. Always pass both,
    and add only what the script can not work without:

    - `-r <path>` to read a path, `-w <path>` only when it has to write
      there. Name the exact file or directory, never the whole home. The
      path has to exist, `wrap` creates a missing one as a directory
    - `-n` for network, `-N` only when it needs the network of the host
      itself, like a service on localhost
    - `-e <VAR>` for an environment variable, like `KUBECONFIG`. The file
      it points to needs its own `-r`

    Tell the user what each permission you added is for. When the script
    can not work in `wrap`, like when it needs root, give the plain path
    instead and say why. `wrap --help` lists the other options.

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

    # Commit, push and merge (mkpr)

    When the user types `mkpr`, commit whatever is still uncommitted, push
    the work, and give them a command that opens a PR and merges it once
    CI is green. `mkpr` is the go-ahead to commit and push, do not push
    without it. When you finish a piece of work, only say that it is ready
    for `mkpr`.

    1. Commit the work on its own branch, created from an up to date
       default branch. Never commit to the default branch, or to a branch
       whose PR is merged or is about something else. Add the files by name
       and leave out changes that are not part of the work, but tell the
       user about them. The work may already exist, also when you did not
       make it: look at the uncommitted changes and the unpushed commits
    2. Push the branch
    3. You have no access to GitHub, so write `/tmp/pr-<topic>.json` for
       the `mkpr` command, which opens the PR:

           {
             "github": "<owner>/<repo>",
             "base": "<default branch>",
             "branch": "feat/topic",
             "title": "feat(scope): summary",
             "body": "Description\n",
             "autoMerge": true
           }

       `autoMerge` waits for the required checks. Without any it merges
       right away, so set it to false when you know the repo has none, and
       when you can not tell, say so
    4. Give the user the command, with the variable expanded:

           mkpr $NIXPAK_HOST_TMP/pr-<topic>.json

    5. When it is done, `/tmp/pr-<topic>.json.log` appears and ends with the
       exit status. Wait for it like for the log in "Missing permissions",
       then give the user the PR link. The PR merges later, so do not say it
       is merged. Delete the old log before you give the command again for
       the same json, or you read the result of the earlier run
  '';
in
{
  home.packages = [ pkgsSinan.mkpr ];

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
