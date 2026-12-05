#!/usr/bin/env bash
set -euo pipefail

REPO=/workspace
DEV="$REPO/.devcontainer"
AGENT_DIR=/home/vscode/.pi/agent

# --- guarded pi-config volume preparation, FIRST (canonical kit block) ------
# The shared blocks are vendored byte-identical copies of the canonical kit
# library (my-agent-setup/.devcontainer/kit, spec R4/D4); drift against the
# canonical copies is checked offline by .devcontainer/drift-check.sh. This
# step runs before any other postCreate write touches the volume: it repairs
# ownership (a named volume can arrive root-owned — repairing before the
# first write is the ordering that avoids EACCES aborts under `set -e`),
# prunes only symlinks that readlink EXACTLY to shared-state paths (the
# retired shared-state experiment's dangling links; a link made on purpose is
# never touched), and scaffolds 700 dirs / 600 files under umask 077. No
# --seed here: the seeds below keep their own louder validation semantics.
bash "$DEV/prepare-pi-config-volume.sh" /home/vscode/.pi

# The workspace bind mount can arrive owned by a host uid that does not match
# vscode; repair it too. The volume's own ownership was repaired above, before
# anything wrote into it.
sudo chown -R vscode:vscode "$REPO"

# Auth and model catalogs are shared with the host and every devcontainer;
# sessions, settings and trust remain in this container's private volume.
sh "$DEV/link-shared-pi-state.sh"

# --- version records (spec R2) ----------------------------------------------
# The image installs exactly what the records say: initializeCommand ran
# resolve-agent-versions.sh before the build and wrote both <subject>.resolved
# files, the Dockerfile copied and installed from them, and this container
# only declares that baked state — it never resolves anything itself. The
# records must exist (a direct `docker build` that skipped initializeCommand
# has none, and guessing would hide the drift these gates exist to catch) and
# an exact pin must equal its record.
for record in pi-cli pi-agent-setup; do
  if [ ! -f "$DEV/$record.resolved" ]; then
    echo "postCreate: missing $DEV/$record.resolved; resolve the agent versions before building (sh $DEV/resolve-agent-versions.sh, which devcontainer.json's initializeCommand runs) and rebuild through devcontainer, not a direct docker build" >&2
    exit 1
  fi
done
for subject in pi-cli pi-agent-setup; do
  bash "$DEV/assert-agent-version-record.sh" "$subject" "$DEV"
done

# --- zsh + Powerlevel10k (canonical kit block) -------------------------------
# The common-utils feature creates ~/.zshrc before postCreate runs; the block
# appends its three lines exactly once and installs shell/p10k.zsh and
# shell/tmux.conf.
bash "$DEV/seed-zsh-p10k.sh" "$DEV"

# --- pi configuration: theme (canonical kit block) ---------------------------
# Installs the kokomi theme and selects it via a jq temp+rename merge that
# never clobbers the rest of the user's settings.
bash "$DEV/merge-theme.sh" "$DEV/pi/themes/kokomi-theme.json" "$AGENT_DIR"

# --- review-triage policy ---
# The policy lives on the private volume, not in the image or the clone, so a
# fresh volume — which is what another host gets — would otherwise start from
# the extension's built-in defaults. Seed this checkout's policy when the volume
# has none, and never overwrite it: from then on the file belongs to whoever runs
# the container, and a rebuild must not undo their edit. Validated with jq first
# and installed through a temp file, so a malformed template fails here instead
# of leaving pi with a policy it cannot parse.
REVIEW_TRIAGE="$AGENT_DIR/review-triage.json"
if [ ! -f "$REVIEW_TRIAGE" ]; then
  if command -v jq >/dev/null 2>&1 \
    && jq -e . "$DEV/pi/review-triage.json" >/dev/null 2>&1 \
    && jq . "$DEV/pi/review-triage.json" > "$REVIEW_TRIAGE.tmp" \
    && [ -s "$REVIEW_TRIAGE.tmp" ]; then
    mv "$REVIEW_TRIAGE.tmp" "$REVIEW_TRIAGE"
  else
    rm -f "$REVIEW_TRIAGE.tmp"
    echo "postCreate: could not install $DEV/pi/review-triage.json into $AGENT_DIR" >&2
    exit 1
  fi
fi

# --- pi package from the image -----------------------------------------
# The image clones the release resolved from pi-agent-setup.version. An exact
# tag is deterministic; "latest" is resolved by the host initialize step before
# the build, and the generated stamp must match the image's actual release.
# This container only declares that baked copy; it never fetches the package.
PI_PACKAGE=/opt/pi-packages/my-agent-setup
PI_PACKAGE_TAG_FILE="$PI_PACKAGE/.pi-agent-setup-tag"
EXPECTED_TAG="$(tr -d '[:space:]' < "$DEV/pi-agent-setup.version")"
if [ "$EXPECTED_TAG" = latest ]; then
  EXPECTED_TAG="$(tr -d '[:space:]' < "$DEV/pi-agent-setup.resolved")"
fi
if [ ! -d "$PI_PACKAGE" ] || [ ! -f "$PI_PACKAGE_TAG_FILE" ]; then
  echo "postCreate: missing baked pi package at $PI_PACKAGE; rebuild the image" >&2
  exit 1
fi
ACTUAL_TAG="$(tr -d '[:space:]' < "$PI_PACKAGE_TAG_FILE")"
if [ "$ACTUAL_TAG" != "$EXPECTED_TAG" ]; then
  echo "postCreate: image carries $ACTUAL_TAG but this checkout resolves $EXPECTED_TAG; rebuild the image (devc rebuild lol-dataset)" >&2
  exit 1
fi

# The installed CLI must be exactly the release the record names: the image's
# install layer asserted it against the same record, so a mismatch here means
# the PATH resolves to some other pi than the image installed.
pi_expected="$(tr -d '[:space:]' < "$DEV/pi-cli.resolved")"
pi_version="$(pi --version)"
if [ "$pi_version" != "$pi_expected" ]; then
  echo "postCreate: pi $pi_expected (pi-cli.resolved) is required; found $pi_version" >&2
  exit 1
fi

# User-level declaration, absolute so the path does not depend on where the
# agent dir lives. Remove any older git clone entry first: two entries would
# load the same extensions twice, and pi exits on the duplicate tools.
if ! command -v jq >/dev/null 2>&1; then
  echo "postCreate: jq is required to declare the baked pi package" >&2
  exit 1
fi
SETTINGS="$AGENT_DIR/settings.json"
jq --arg pkg "$PI_PACKAGE" '
  .packages = (((.packages // [])
    | map(select((if type == "object" then (.source // "") else . end) | tostring | test("my-agent-setup") | not))) + [$pkg])
' "$SETTINGS" > "$SETTINGS.tmp" && [ -s "$SETTINGS.tmp" ] \
  && mv "$SETTINGS.tmp" "$SETTINGS" \
  || { rm -f "$SETTINGS.tmp"; echo "postCreate: could not record $PI_PACKAGE in $SETTINGS" >&2; exit 1; }

# --- project trust (canonical kit block) --------------------------------------
# Project trust makes /workspace/.pi/settings.json effective. Merge, never
# replace: an older volume may trust another path.
bash "$DEV/merge-trust.sh" "$REPO" "$AGENT_DIR"

# Note: extensions and skills live in "$REPO/.pi/" itself (that directory is
# gitignored). Do not link them from "$REPO/extensions" and "$REPO/skills" —
# those paths no longer exist, and "ln -sfn" would drop a dangling symlink
# *inside* the real directories.

# --- git identity ---
# Commit metadata is public the moment a branch is pushed: the author and
# committer addresses and every `Co-authored-by:` trailer live in the commit
# object, so a personal address there can only be removed by rewriting every
# branch and tag — and even then it survives in forks and in GitHub's cached
# commit views. Pin the identity to the GitHub noreply address before any commit
# can be made.
#
# Apply it here because a personal identity does not belong in an image others
# may build, and postCreate re-runs on every container creation. `--global`,
# matching the scope `git commit` reads.
#
# The identity is derived from whoever is authenticated with gh, not baked in as
# a name and address: this repository is shared between two people, and each one
# pushes from their own account. Deriving it keeps every commit attributed to
# the account that pushed it, and keeps the address a GitHub noreply one, which
# is what makes a personal address impossible to leak into public history.
if gh auth status >/dev/null 2>&1 \
  && gh_login=$(gh api user --jq .login 2>/dev/null) \
  && gh_id=$(gh api user --jq .id 2>/dev/null) \
  && [ -n "$gh_login" ] && [ -n "$gh_id" ]; then
  git config --global user.name "$gh_login"
  git config --global user.email "${gh_id}+${gh_login}@users.noreply.github.com"
else
  # Offline or not logged in yet: leave any existing identity alone rather than
  # guessing, and say so, because a commit made now would carry a default one.
  echo "[postCreate] gh is not authenticated (or the API is unreachable); git identity left as-is." >&2
  echo "[postCreate]   run: gh auth login --hostname github.com --git-protocol https --web" >&2
fi

# --- clipboard (canonical kit block) ------------------------------------------
# The host injects WAYLAND_DISPLAY and DISPLAY into the container, but neither
# socket exists here. pi's clipboard helper then finds no wl-copy/xclip and
# reports the clipboard as unavailable. Install the OSC 52 shim under all three
# names so whichever it tries works, and the outer terminal owns the clipboard.
bash "$DEV/install-osc52-clipboard.sh" "$DEV/shell/osc52-clipboard"

# --- gh (canonical kit block) ---------------------------------------------------
# The token is not in the image and never in git. It arrives as GH_TOKEN from
# the host environment (devcontainer.json), so this container gets the same
# credential as the others without sharing a volume. GH_CONFIG_DIR only holds
# gh's non-secret config on this container's private volume. Creating the
# directory here is all this needs to do; an unauthenticated gh is still useful
# (it reads public repos fine). The volume was repaired above, before the
# first write into it.
bash "$DEV/gh-auth-section.sh"

# --- pi model catalogs (canonical kit block, warn-only) -------------------------
# The judge the policy names can be newer than the model list pi ships with, so a
# fresh volume does not have it and the judge fails with "not in pi's catalogue"
# until one refresh has run. A container with no network or no provider key must
# still come up usable: hence a warning, not an exit.
AGENT_DIR="$AGENT_DIR" bash "$DEV/refresh-model-catalog.sh" "$DEV/pi/review-triage.json"

echo "pi coding-agent ready. Sessions persist in the private lol-dataset-pi-config volume."
