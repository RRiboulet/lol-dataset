FROM mcr.microsoft.com/devcontainers/base:bookworm

# gh's token lives in the pi-config volume (see docker-compose.yml), not in this
# image and not in the container-local home — /home/vscode is discarded on
# rebuild, /home/vscode/.pi is a named volume. Set here rather than mid-file so
# every later layer and postCreate sees it.
ENV GH_CONFIG_DIR=/home/vscode/.pi/gh
ENV GH_PROMPT_DISABLED=1

# Node is needed because the extension tests execute TypeScript directly;
# Node 24+ strips types natively, so there is no build step.
RUN curl -fsSL https://deb.nodesource.com/setup_lts.x | bash - \
    && apt-get install -y nodejs

# tmux is not optional: the subagent extension creates one tmux session per
# delegated run and reports pane state back to the parent.
#
# unzip unpacks downloaded tool archives; the Android SDK it was originally
# added for is not installed here any more (it was only needed by one project
# and Google publishes no arm64 Linux build tools).
RUN apt-get update && export DEBIAN_FRONTEND=noninteractive \
    && apt-get install -y tmux git curl jq unzip \
    && rm -rf /var/lib/apt/lists/*

# Give non-interactive shells a no-op git editor. Nothing here sets core.editor,
# so git falls back to vi, and vi blocks forever when stdin is not a terminal:
# `git rebase --continue`, `git commit --amend` without -m and `git rebase -i`
# then hang an agent's command instead of failing, leaving the work staged with
# no error to read - a rebase that looks "stuck" when it is only waiting on an
# editor nobody can see. `true` accepts the existing message unchanged, and a
# bare `git commit` with no message aborts instead of hanging. BASH_ENV is read
# by non-interactive bash only, so an interactive shell keeps its real editor.
RUN printf 'export GIT_EDITOR=true\n' > /etc/agent-bash-env
ENV BASH_ENV=/etc/agent-bash-env

# gh (GitHub CLI) is how branches reach the remote: `gh pr create` / `gh pr merge`
# drive the PR workflow, and `gh auth setup-git` makes plain `git push` work
# afterwards by installing gh as git's credential helper. Installed from GitHub's
# apt repo so it survives this layer rather than being apted in by hand at runtime,
# which a rebuild would silently drop.
#
# The token itself is NOT baked in. `GH_CONFIG_DIR` points at the pi-config volume
# (see docker-compose.yml), so `gh auth login` survives a rebuild: /home/vscode is
# container-local and is discarded, while /home/vscode/.pi is a named volume.
# `curl | dd` would mask curl's exit status and leave a 0-byte keyring, which apt
# reports as NO_PUBKEY rather than "could not fetch the key". -o plus `test -s`
# keeps the diagnostic honest.
RUN curl -fsSL -o /usr/share/keyrings/githubcli-archive-keyring.gpg \
      https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    && test -s /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update && export DEBIAN_FRONTEND=noninteractive \
    && apt-get install -y gh \
    && rm -rf /var/lib/apt/lists/* \
    && gh --version \
    && test "${GH_CONFIG_DIR#/home/vscode/.pi}" = "/gh"

# The version-policy gate every install layer runs first: it fails the build
# when an exact pin no longer matches the record it is about to install from
# (a pin moved without re-running resolve-agent-versions.sh), while a
# "latest" policy may differ from its record; a missing or empty file fails
# loudly instead of comparing to nothing. Offline coverage:
# .devcontainer/assert-agent-version-record.test.sh (run by
# check-agent-versions.sh and CI).
COPY .devcontainer/assert-agent-version-record.sh /tmp/agent-versions/assert-agent-version-record.sh

# The pi coding agent CLI, from the recorded resolution (spec R2), not
# @latest: an unpinned CLI is what made no two builds alike (mixed-family
# issue #52). pi-cli.version is either "latest" (npm's dist-tags.latest at
# initializeCommand time) or an exact pin; devcontainer.json's
# initializeCommand runs resolve-agent-versions.sh before the build and
# writes pi-cli.resolved - the record this layer copies and installs.
# Copying the version file next to the record makes a change on either side -
# a moved pin or a moved "latest" - invalidate this cached layer on the next
# rebuild. The record is required, not guessed: a direct `docker build` that
# skips the initialize step has no resolution to install from, and the RUN
# below fails it naming the resolver fix, rather than re-resolving "latest"
# inline (which would silently build a different CLI than every devcontainer
# run; unsupported by design, spec A3).
COPY .devcontainer/pi-cli.* /tmp/agent-versions/pi-cli/
RUN if [ ! -f /tmp/agent-versions/pi-cli/pi-cli.resolved ]; then \
      echo "build error: pi-cli.resolved is missing; resolve the agent versions before building (sh .devcontainer/resolve-agent-versions.sh, which devcontainer.json's initializeCommand runs) and rebuild through devcontainer, not a direct docker build" >&2; \
      exit 1; \
    fi \
    && version="$(cat /tmp/agent-versions/pi-cli/pi-cli.resolved)" \
    && /tmp/agent-versions/assert-agent-version-record.sh pi-cli /tmp/agent-versions/pi-cli \
    && npm cache clean --force \
    && npm install -g --no-audit --no-fund "@earendil-works/pi-coding-agent@$version" \
    && pi --version \
    && test "$(pi --version)" = "$version"

# The shared pi package (extensions + skills). pi-agent-setup.version is
# either an exact stable tag or "latest"; devcontainer.json's initializeCommand
# resolves it before the build and writes pi-agent-setup.resolved. Copying that
# generated file makes a new release invalidate this cached clone layer. The
# clone lives outside $AGENT_DIR so a named volume cannot freeze the package
# at the first container's copy.
COPY .devcontainer/pi-agent-setup.* /tmp/
ARG PI_AGENT_SETUP_TAG=latest
# The record is required, not guessed: a direct `docker build` that skips the
# initialize step has no resolution to install from, and the RUN below fails
# it naming the resolver fix, rather than resolving "latest" by itself (which
# would silently build a different release than every devcontainer run;
# unsupported by design, spec A3). The resolution lives exclusively in
# initializeCommand: exactly one path resolves versions (spec R2).
RUN test "${PI_AGENT_SETUP_TAG}" = "$(tr -d '\r\n' < /tmp/pi-agent-setup.version)" \
    && if [ ! -f /tmp/pi-agent-setup.resolved ]; then \
         echo "build error: pi-agent-setup.resolved is missing; resolve the agent versions before building (sh .devcontainer/resolve-agent-versions.sh, which devcontainer.json's initializeCommand runs) and rebuild through devcontainer, not a direct docker build" >&2; \
         exit 1; \
       fi \
    && /tmp/agent-versions/assert-agent-version-record.sh pi-agent-setup /tmp \
    && setup_tag="$(tr -d '\r\n' < /tmp/pi-agent-setup.resolved)" \
    && printf '%s\n' "${setup_tag}" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' \
    && mkdir -p /opt/pi-packages \
    && git clone --depth 1 --branch "${setup_tag}" \
         https://github.com/RRiboulet/my-agent-setup.git \
         "/opt/pi-packages/my-agent-setup-${setup_tag}" \
    && ln -sfn "my-agent-setup-${setup_tag}" /opt/pi-packages/my-agent-setup \
    && test -f /opt/pi-packages/my-agent-setup/package.json \
    && printf '%s\n' "${setup_tag}" > "/opt/pi-packages/my-agent-setup-${setup_tag}/.pi-agent-setup-tag" \
    && rm -f /tmp/pi-agent-setup.version /tmp/pi-agent-setup.resolved
ENV PI_AGENT_SETUP_TAG=${PI_AGENT_SETUP_TAG}
LABEL org.rriboulet.pi-package="${PI_AGENT_SETUP_TAG}"

# Powerlevel10k (standalone; no Oh My Zsh required)
RUN git clone --depth=1 https://github.com/romkatv/powerlevel10k.git /home/vscode/powerlevel10k \
    && chown -R vscode:vscode /home/vscode/powerlevel10k

RUN mkdir -p /home/vscode/.pi/agent

WORKDIR /workspace

COPY .devcontainer/shell/aliases.zsh /home/vscode/.aliases.zsh

RUN cat <<'EOF' >> /home/vscode/.zshrc
source /home/vscode/.aliases.zsh
EOF

# gh's credential helper, system-wide, so `git push` works in a FRESH container.
# `gh auth setup-git` writes to ~/.gitconfig, which is on the container-local
# overlay and is discarded on rebuild — the token survives (it lives in the volume)
# but the thing that lets git USE it does not, so push breaks after every rebuild.
# The empty-value line first, exactly as gh writes it, to shadow the helper
# vscode-server installs system-wide.
RUN git config --system credential.https://github.com.helper '' \
    && git config --system credential.https://github.com.helper '!/usr/bin/gh auth git-credential' \
    && git config --system credential.https://gist.github.com.helper '' \
    && git config --system credential.https://gist.github.com.helper '!/usr/bin/gh auth git-credential' \
    && git config --system alias.st status \
    && git config --system alias.co checkout \
    && git config --system alias.br branch \
    && git config --system alias.last 'log -1 HEAD --stat' \
    && git config --system alias.lg 'log --oneline --decorate --graph -20'

RUN chown vscode:vscode /home/vscode/.aliases.zsh /home/vscode/.zshrc