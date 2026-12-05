#!/bin/sh
# Fail when the recorded agent-version policy and this checkout drift.
#
# Two subjects, one version file each in .devcontainer (spec R2, ticket 04):
# pi-cli (the CLI, "latest" tracks its registry) and pi-agent-setup (the pi
# package release, "latest" tracks the newest stable tag). This is the cheap,
# offline check that the resolver, Dockerfile and postCreate agree; building
# the image is `devc rebuild lol-dataset`'s job on the VM. It replaces
# check-pi-agent-setup.sh with the same posture: validate the wiring, not
# whichever release happens to be newest upstream today.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
devc="$root/.devcontainer"
dockerfile="$devc/Dockerfile"
post_create="$devc/postCreate.sh"
config="$devc/devcontainer.json"
resolver="$devc/resolve-agent-versions.sh"
gate="$devc/assert-agent-version-record.sh"
package_path=/opt/pi-packages/my-agent-setup

fail() {
	printf 'agent-versions: %s\n' "$*" >&2
	exit 1
}

# check_subject <subject> - the version file exists and holds a value the
# resolver accepts. "latest" or an exact pin for every subject; exact pins
# are validated by shape.
check_subject() {
	file="$devc/$1.version"
	[ -f "$file" ] || fail "missing $file"
	want=$(tr -d '[:space:]' < "$file")
	case $1 in
	pi-cli)
		case "$want" in
		latest) ;;
		[0-9]*.[0-9]*.[0-9]*)
			printf '%s\n' "$want" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' ||
				fail "invalid version '$want' in $file"
			;;
		*) fail "expected 'latest' or an X.Y.Z version in $file, got '$want'" ;;
		esac
		;;
	pi-agent-setup)
		case "$want" in
		latest) ;;
		v[0-9]*.[0-9]*.[0-9]*)
			printf '%s\n' "$want" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' ||
				fail "invalid release tag '$want' in $file"
			;;
		*) fail "expected 'latest' or a stable vX.Y.Z tag in $file, got '$want'" ;;
		esac
		;;
	*) fail "unknown subject '$1'" ;;
	esac
}

for subject in pi-cli pi-agent-setup; do
	check_subject "$subject"
done

[ -f "$resolver" ] || fail "missing $resolver"
[ -f "$gate" ] || fail "missing $gate"

# --- exactly one resolution path, outside the build (spec R2/A3) -------------
# The direct-build fallback that resolved "latest" inside the build must stay
# gone; resolution belongs to initializeCommand alone.
! grep -Fq 'git ls-remote' "$dockerfile" ||
	fail "Dockerfile still resolves a record inside the build; initializeCommand owns the resolution"

# --- the Dockerfile runs the version-policy gate before installing ---------
grep -Fq 'COPY .devcontainer/assert-agent-version-record.sh /tmp/agent-versions/assert-agent-version-record.sh' "$dockerfile" ||
	fail "Dockerfile does not copy the version-policy gate into the build"
grep -Fq '/tmp/agent-versions/assert-agent-version-record.sh pi-cli /tmp/agent-versions/pi-cli' "$dockerfile" ||
	fail "Dockerfile does not gate the pi-cli policy against its record"
grep -Fq '/tmp/agent-versions/assert-agent-version-record.sh pi-agent-setup /tmp' "$dockerfile" ||
	fail "Dockerfile does not gate the pi-agent-setup policy against its record"

# --- the Dockerfile consumes the records -----------------------------------
grep -Fq 'COPY .devcontainer/pi-cli.* /tmp/agent-versions/pi-cli/' "$dockerfile" ||
	fail "Dockerfile does not copy the pi-cli policy and record"
grep -Fq 'npm install -g --no-audit --no-fund "@earendil-works/pi-coding-agent@$version"' "$dockerfile" ||
	fail "Dockerfile does not install the recorded pi release"
grep -Fq 'test "$(pi --version)" = "$version"' "$dockerfile" ||
	fail "Dockerfile does not assert the installed pi version against the record"

want=$(tr -d '[:space:]' < "$devc/pi-agent-setup.version")
grep -Fxq "ARG PI_AGENT_SETUP_TAG=$want" "$dockerfile" ||
	fail "Dockerfile ARG PI_AGENT_SETUP_TAG does not equal $want"

grep -Fq 'COPY .devcontainer/pi-agent-setup.* /tmp/' "$dockerfile" ||
	fail "Dockerfile does not copy the policy and resolved release into the build"

grep -Fq 'git clone --depth 1 --branch "${setup_tag}"' "$dockerfile" ||
	fail "Dockerfile does not clone the resolved release"

grep -Fq 'ln -sfn "my-agent-setup-${setup_tag}" /opt/pi-packages/my-agent-setup' "$dockerfile" ||
	fail "Dockerfile does not expose the resolved clone at $package_path"

grep -Fq 'printf '\''%s\n'\'' "${setup_tag}" > "/opt/pi-packages/my-agent-setup-${setup_tag}/.pi-agent-setup-tag"' "$dockerfile" ||
	fail "Dockerfile does not stamp the image with the resolved release"

grep -Fxq 'ENV PI_AGENT_SETUP_TAG=${PI_AGENT_SETUP_TAG}' "$dockerfile" ||
	fail "Dockerfile does not export PI_AGENT_SETUP_TAG to the container"

grep -Fxq 'LABEL org.rriboulet.pi-package="${PI_AGENT_SETUP_TAG}"' "$dockerfile" ||
	fail "Dockerfile does not label the image with the release policy"

# A build without records must fail naming the resolver fix, not fall back.
grep -Fq 'resolve-agent-versions.sh, which devcontainer.json' "$dockerfile" ||
	fail "Dockerfile does not fail a direct build with the resolver fix in the message"

# --- devcontainer.json runs the resolver ------------------------------------
grep -Fq 'resolve-agent-versions.sh' "$config" ||
	fail "devcontainer.json does not resolve the records in initializeCommand"

# --- postCreate reads the records and gates on them --------------------------
grep -Fq "PI_PACKAGE=$package_path" "$post_create" ||
	fail "postCreate does not declare the baked package path"

grep -Fq 'pi-agent-setup.version' "$post_create" ||
	fail "postCreate does not read this checkout's release policy"

grep -Fq 'pi-agent-setup.resolved' "$post_create" ||
	fail "postCreate does not compare the baked release with the resolved stamp"

grep -Fq 'for record in pi-cli pi-agent-setup; do' "$post_create" ||
	fail "postCreate does not require both records"

grep -Fq 'for subject in pi-cli pi-agent-setup; do' "$post_create" ||
	fail "postCreate does not run the version-policy gate on both subjects"

grep -Fq 'assert-agent-version-record.sh" "$subject" "$DEV"' "$post_create" ||
	fail "postCreate does not call the version-policy gate on this checkout's records"

grep -Fq 'pi-cli.resolved) is required; found' "$post_create" ||
	fail "postCreate does not check the installed pi version against its record"

# --- postCreate adopts the guarded volume-prep contract first (spec R3) ------
grep -Fq 'prepare-pi-config-volume.sh" /home/vscode/.pi' "$post_create" ||
	fail "postCreate does not run the guarded volume preparation first"

# --- shared blocks are vendored from the canonical kit (spec R4) -------------
for block in prepare-pi-config-volume.sh seed-zsh-p10k.sh merge-theme.sh \
	merge-trust.sh install-osc52-clipboard.sh gh-auth-section.sh \
	refresh-model-catalog.sh; do
	grep -Fq "$block" "$post_create" ||
		fail "postCreate does not call the vendored canonical block $block"
done

# --- the offline suites the CI workflow runs ---------------------------------
sh "$devc/resolve-agent-versions.test.sh"
sh "$devc/assert-agent-version-record.test.sh"
sh "$devc/shared-pi-state.test.sh"

printf 'agent-versions policy %s/%s: resolver, Dockerfile, devcontainer.json and postCreate agree\n' \
	"$(tr -d '[:space:]' < "$devc/pi-cli.version")" "$want"
