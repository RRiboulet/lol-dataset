#!/bin/sh
# Offline behaviour tests for resolve-agent-versions.sh. Fake git and fake npm
# keep the tests independent of upstream's release schedules and network
# availability. Both subjects (pi-cli, pi-agent-setup) are covered, including
# the together-or-not-at-all record contract.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' 0 HUP INT TERM
mkdir -p "$tmp/repo/.devcontainer" "$tmp/bin"
cp "$root/.devcontainer/resolve-agent-versions.sh" "$tmp/repo/.devcontainer/resolve-agent-versions.sh"

cat > "$tmp/bin/git" <<'EOF'
#!/bin/sh
case "${FAKE_GIT_MODE:-tags}" in
tags)
	cat <<'TAGS'
1111111111111111111111111111111111111111	refs/tags/v10.0.0-rc1
2222222222222222222222222222222222222222	refs/tags/v9.1.0
3333333333333333333333333333333333333333	refs/tags/v9.0.0
4444444444444444444444444444444444444444	refs/tags/v2.10.0
5555555555555555555555555555555555555555	refs/tags/not-a-release
TAGS
	;;
empty)
	printf '%s\n' '6666666666666666666666666666666666666666666	refs/tags/v10.0.0-rc1'
	;;
fail)
	exit 1
	;;
*) exit 2 ;;
esac
EOF
chmod +x "$tmp/bin/git"

cat > "$tmp/bin/npm" <<'EOF'
#!/bin/sh
case "${FAKE_NPM_MODE:-ok}" in
ok)
	printf '%s\n' '1.7.0'
	;;
stale)
	printf '%s\n' '1.6.9'
	;;
junk)
	printf '%s\n' 'not-a-version'
	;;
fail)
	exit 1
	;;
*) exit 2 ;;
esac
EOF
chmod +x "$tmp/bin/npm"

devc="$tmp/repo/.devcontainer"
cli_version="$devc/pi-cli.version"
cli_resolved="$devc/pi-cli.resolved"
setup_version="$devc/pi-agent-setup.version"
setup_resolved="$devc/pi-agent-setup.resolved"
resolver="$devc/resolve-agent-versions.sh"

run_resolver() {
	PATH="$tmp/bin:$PATH" sh "$resolver"
}

# --- both subjects resolve "latest" ----------------------------------------
printf '%s\n' latest > "$cli_version"
printf '%s\n' latest > "$setup_version"
run_resolver >/dev/null
[ "$(cat "$cli_resolved")" = 1.7.0 ] || {
	echo 'pi-cli latest did not resolve from the registry' >&2
	exit 1
}
[ "$(cat "$setup_resolved")" = v9.1.0 ] || {
	echo 'pi-agent-setup latest did not select the newest stable semver tag' >&2
	exit 1
}

# --- a re-run with unchanged inputs is byte-identical -----------------------
cp "$cli_resolved" "$tmp/cli.before"
cp "$setup_resolved" "$tmp/setup.before"
run_resolver >/dev/null
cmp -s "$cli_resolved" "$tmp/cli.before" || {
	echo 'a re-run did not produce a byte-identical pi-cli record' >&2
	exit 1
}
cmp -s "$setup_resolved" "$tmp/setup.before" || {
	echo 'a re-run did not produce a byte-identical pi-agent-setup record' >&2
	exit 1
}

# --- exact pins stay offline and deterministic ------------------------------
printf '%s\n' 1.6.2 > "$cli_version"
printf '%s\n' v1.2.3 > "$setup_version"
PATH="$tmp/bin:$PATH" FAKE_NPM_MODE=fail FAKE_GIT_MODE=fail sh "$resolver" >/dev/null
[ "$(cat "$cli_resolved")" = 1.6.2 ] || {
	echo 'an exact pi-cli pin did not stay offline and deterministic' >&2
	exit 1
}
[ "$(cat "$setup_resolved")" = v1.2.3 ] || {
	echo 'an exact pi-agent-setup pin did not stay offline and deterministic' >&2
	exit 1
}

# --- records land together or not at all ------------------------------------
printf '%s\n' 1.6.2 > "$cli_resolved"
printf '%s\n' v1.2.3 > "$setup_resolved"
printf '%s\n' latest > "$cli_version"
printf '%s\n' latest > "$setup_version"
if PATH="$tmp/bin:$PATH" FAKE_GIT_MODE=empty sh "$resolver" >/dev/null 2>&1; then
	echo 'resolver unexpectedly accepted a remote with no stable release tag' >&2
	exit 1
fi
[ "$(cat "$cli_resolved")" = 1.6.2 ] || {
	echo 'a failed run let the pi-cli record move without its sibling' >&2
	exit 1
}
[ "$(cat "$setup_resolved")" = v1.2.3 ] || {
	echo 'a failed run disturbed the pi-agent-setup record' >&2
	exit 1
}

# --- failures ----------------------------------------------------------------
expect_fail_with() {
	if FAKE_GIT_MODE=$1 FAKE_NPM_MODE=ok PATH="$tmp/bin:$PATH" sh "$resolver" >/dev/null 2>&1; then
		echo "resolver unexpectedly accepted $2" >&2
		exit 1
	fi
}

printf '%s\n' latest > "$cli_version"
printf '%s\n' main > "$setup_version"
expect_fail_with fail 'an arbitrary branch name'
expect_fail_with empty 'a remote with no stable release tag'

printf '%s\n' latest > "$setup_version"
expect_fail_with junk 'a registry answer that is not a version'
expect_fail_with fail 'an unreachable registry'

printf '%s\n' 1.2 > "$cli_version"
expect_fail_with ok 'a malformed exact pi-cli version'

printf '%s\n' v1.2 > "$setup_version"
expect_fail_with ok 'a malformed exact tag'

if find "$devc" -name '.*.tmp.*' | grep -q .; then
	echo 'resolver left a temporary stamp behind' >&2
	exit 1
fi

printf 'agent-versions resolver: both subjects, atomicity, idempotency and failure cases passed\n'
