"""Derive the kubeconfig of a sandboxed coding agent from the user's own.

Runs before the sandbox starts, with the user's credentials. For each context
of the user's kubeconfig ($KUBECONFIG or ~/.kube/config) it applies the agent
manifests as $USER-agent and mints a short lived token for that service
account. The result keeps the clusters and contexts but swaps every user for
that token, so the user's own credentials never reach the sandbox, and neither
does anything that can mint more tokens. A context that fails is left out.
$AGENT_KUBE_CONTEXTS, a space separated list, limits which contexts are used.

With --background it returns at once and does the work in a detached process,
logging to the kubeconfig path plus .log. Until it is done the sandbox sees a
kubeconfig without clusters.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from typing import Any

type Kubeconfig = dict[str, Any]

TOKEN_DURATION = "72h"
AGENT_NAMESPACE = "kube-system"
USER_PLACEHOLDER = "@USER@"
FALLBACK_KUBECONFIG: Kubeconfig = {
    "apiVersion": "v1",
    "kind": "Config",
    "clusters": [],
    "contexts": [],
    "users": [],
}
# NOTE: the user ends up in object names, which only take a lowercase dns label
VALID_USER = re.compile(r"^[a-z0-9]([a-z0-9-]*[a-z0-9])?$")


def err(message: str) -> None:
    if sys.stderr.isatty():
        message = f"\033[31;1m{message}\033[0m"
    print(f"nixpak-kube-agent: {message}", file=sys.stderr, flush=True)


def kubectl(*args: str) -> str | None:
    """Run kubectl, return its stdout, or None when it fails.

    Its stderr goes to the user as is. It gets no stdin, so an exec
    credential plugin of the user cannot read from ours.
    """
    result = subprocess.run(
        ["kubectl", *args],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        return None
    return result.stdout


def write_private(path: str, content: str) -> None:
    """Write content to path, readable only by the user, replacing it at once.

    The sandbox binds the file, so it never sees a half written one.
    """
    directory = os.path.dirname(os.path.abspath(path))
    fd, part = tempfile.mkstemp(dir=directory, prefix=".nixpak-kube-agent-")
    try:
        with os.fdopen(fd, "w") as file:
            file.write(content)
        os.replace(part, path)
    except BaseException:
        os.unlink(part)
        raise


def detach(log_path: str) -> bool:
    """Fork a process that is not our child, True in it, False in us.

    The nixpak launcher waits for every child before it exits, so the work
    runs in a grandchild that init adopts. Its output goes to log_path, as it
    would otherwise draw over the agent's TUI.
    """
    sys.stdout.flush()
    sys.stderr.flush()
    child = os.fork()
    if child > 0:
        os.waitpid(child, 0)
        return False

    os.setsid()
    if os.fork() > 0:
        os._exit(0)

    log = os.open(log_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    null = os.open(os.devnull, os.O_RDONLY)
    os.dup2(null, 0)
    os.dup2(log, 1)
    os.dup2(log, 2)
    os.close(null)
    os.close(log)
    return True


def setup_context(context: str, agent: str, manifests_path: str) -> str | None:
    """Apply the agent manifests on a context and mint a token, or None."""
    applied = kubectl(
        "apply",
        "--context",
        context,
        "--server-side",
        "--force-conflicts",
        "--field-manager",
        "nixpak-kube-agent",
        "--filename",
        manifests_path,
    )
    if applied is None:
        err(f"cannot apply the {agent} rbac on {context}, leaving it out")
        return None

    token = kubectl(
        "create",
        "token",
        agent,
        "--context",
        context,
        "--namespace",
        AGENT_NAMESPACE,
        "--duration",
        TOKEN_DURATION,
    )
    if not token:
        err(f"cannot mint a token on {context}, leaving it out")
        return None
    return token.strip()


def derive(
    config: Kubeconfig, agent: str, tokens: dict[str, str]
) -> Kubeconfig:
    """The user's kubeconfig with every user swapped for an agent token.

    Only contexts with a token are kept, along with the clusters they use.
    """
    contexts: list[Kubeconfig] = [
        context
        for context in config.get("contexts") or []
        if context["name"] in tokens
    ]
    used_clusters: set[str] = {
        context["context"]["cluster"] for context in contexts
    }

    current: str = config.get("current-context", "")
    if current not in tokens:
        current = contexts[0]["name"] if contexts else ""

    def user_name(context: Kubeconfig) -> str:
        return f"{agent}@{context['name']}"

    return {
        "apiVersion": "v1",
        "kind": "Config",
        "current-context": current,
        "clusters": [
            cluster
            for cluster in config.get("clusters") or []
            if cluster["name"] in used_clusters
        ],
        "contexts": [
            {
                "name": context["name"],
                "context": {**context["context"], "user": user_name(context)},
            }
            for context in contexts
        ],
        "users": [
            {
                "name": user_name(context),
                "user": {"token": tokens[context["name"]]},
            }
            for context in contexts
        ],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--manifests",
        required=True,
        help=f"agent manifests, with {USER_PLACEHOLDER} for the user",
    )
    parser.add_argument(
        "--background",
        action="store_true",
        help="return at once and do the work in a detached process",
    )
    parser.add_argument("out", help="where to write the agent kubeconfig")
    args = parser.parse_args()

    os.umask(0o077)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    write_private(args.out, json.dumps(FALLBACK_KUBECONFIG))

    if args.background and not detach(f"{args.out}.log"):
        return

    user = os.environ.get("USER", "")
    if not VALID_USER.match(user):
        err(
            f"$USER '{user}' is not a valid kubernetes name, "
            "starting without clusters"
        )
        return
    agent = f"{user}-agent"

    names = os.environ.get("AGENT_KUBE_CONTEXTS")
    if names is None:
        names = kubectl("config", "get-contexts", "--output", "name") or ""
    contexts = names.split()

    with open(args.manifests) as file:
        manifests = file.read().replace(USER_PLACEHOLDER, user)

    tokens: dict[str, str] = {}
    with tempfile.NamedTemporaryFile("w", suffix=".json") as file:
        file.write(manifests)
        file.flush()
        for context in contexts:
            token = setup_context(context, agent, file.name)
            if token is not None:
                tokens[context] = token

    raw = kubectl("config", "view", "--flatten", "--raw", "--output", "json")
    if raw is None:
        err("cannot read your kubeconfig, starting without clusters")
        return
    write_private(args.out, json.dumps(derive(json.loads(raw), agent, tokens)))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:  # noqa: BLE001
        err(f"{error}, starting without clusters")
