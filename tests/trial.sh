#!/bin/sh
# Run the README's walkthrough with the batfiles on PATH, or the one named by
# $BATFILES, and check the results. Everything happens in a temporary
# directory, on a copy of this repository, without network access.

set -eu

bat="${BATFILES:-batfiles}"
source="$(cd "$(dirname "$0")/.." && pwd)"
demo="$(mktemp -d)"
trap 'rm -rf "$demo"' EXIT

mkdir "$demo/repo" "$demo/home"
(cd "$source" && tar -cf - --exclude=.git --exclude=./target .) | (cd "$demo/repo" && tar -xf -)
cd "$demo/repo"

export HOME="$demo/home" GIT_CONFIG_NOSYSTEM=1
export BATFILES_DIR="$demo/repo" BATFILES_HOME="$demo/home"
export BATFILES_CONFIG_DIR="$demo/config" BATFILES_CACHE_DIR="$demo/cache"
export BATFILES_STATE_DIR="$demo/state"
agent="$BATFILES_HOME/.config/coding-agents-demo"
out=

fail() {
	printf 'FAILED: %s\n' "$1" >&2
	printf 'last output:\n%s\n' "$out" >&2
	exit 1
}

# Run batfiles, keeping what it printed in $out.
run() {
	printf '+ batfiles %s\n' "$*"
	out="$("$bat" "$@" 2>&1)" || fail "batfiles $* exited with an error"
}

says() {
	case "$out" in
	*"$1"*) ;;
	*) fail "expected the output to contain: $1" ;;
	esac
}

silent() {
	[ -z "$out" ] || fail "expected no output"
}

# models <directory> <model>...: the generated file lists exactly these.
models() {
	file="$1/models.conf"
	shift
	[ "$(sed -n 's/^model\.[0-9]* = //p' "$file" | tr '\n' ' ')" = "$* " ] ||
		fail "$file does not list exactly: $*"
}

# offers <JSON list>: the agent's settings hold exactly this list.
offers() {
	grep -qF "\"availableModels\": $1" "$agent/settings.json" || fail "settings.json does not offer $1"
}

backups() {
	find "$agent" -name '*.batfiles-backup-*' | wc -l | tr -d ' '
}

run --version
printf '%s\n' "$out"

# Preview: names the setting and changes nothing. No value is shown.
mkdir -p "$agent"
cp examples/settings.json "$agent/settings.json"
run vars set MODEL_PROFILE best
run sync --dry-run -v
says "would render $agent/models.conf"
says "would back up $agent/settings.json to "
says 'would assign ["provider", "availableModels"]'
says "would run agent-reload"
case "$out" in *model-c*) fail "the preview shows a value" ;; esac
[ "$(ls -A "$agent")" = settings.json ] || fail "the preview wrote a file"
cmp examples/settings.json "$agent/settings.json" || fail "the preview changed the settings"

# First sync: one line of the settings changes.
run sync
says "The model list changed."
models "$agent" model-a model-b model-c
offers '["model-a", "model-b", "model-c"]'
[ "$(backups)" = 1 ] || fail "expected one backup"
changed="$(diff "$agent"/settings.json.batfiles-backup-* "$agent/settings.json" | grep -c '^[<>]' || true)"
[ "$changed" = 2 ] || fail "expected one changed line in settings.json"

# Unchanged repeat: nothing is written or run.
run sync
silent
run sync -v
says "unchanged $agent/models.conf"
says "unchanged $agent/settings.json"
says "not run: nothing it follows changed"
[ "$(backups)" = 1 ] || fail "an unchanged sync made a backup"

# Another profile for one run. The setting batfiles does not manage is kept.
sed -i.orig 's/"lastUsedModel": "model-b"/"lastUsedModel": "model-c"/' "$agent/settings.json"
run sync --var MODEL_PROFILE=worst
says "The model list changed."
models "$agent" model-d
offers '["model-d"]'
grep -qF '"lastUsedModel": "model-c"' "$agent/settings.json" || fail "an unmanaged setting was changed"
grep -qF '"/path/to/your/project"' "$agent/settings.json" || fail "an unmanaged setting was lost"

# The other two ways to choose one, and the manifest's own choice.
run sync
models "$agent" model-a model-b model-c
printf '+ BATFILES_VAR_MODEL_PROFILE=worst\n'
export BATFILES_VAR_MODEL_PROFILE=worst
run sync
models "$agent" model-d
unset BATFILES_VAR_MODEL_PROFILE
run vars unset MODEL_PROFILE
run sync
case "$(uname -m)" in
aarch64 | arm64) models "$agent" model-d ;;
*) models "$agent" model-a model-b model-c ;;
esac
run vars set MODEL_PROFILE best

# Machine data replaces the whole table, so `worst` is gone.
cp examples/data.toml "$BATFILES_CONFIG_DIR/data.toml"
run sync
models "$agent" model-a
before="$(cat "$agent/models.conf" "$agent/settings.json")"
printf '+ batfiles sync --var MODEL_PROFILE=worst (must fail)\n'
if out="$("$bat" sync --var MODEL_PROFILE=worst 2>&1)"; then fail "a missing profile was accepted"; fi
says "agent/models.conf.tmpl cannot be rendered"
[ "$(cat "$agent/models.conf" "$agent/settings.json")" = "$before" ] || fail "a failed sync wrote a file"
run sync
silent

# Included three times, from this copy instead of the published repository.
git init -q
git add -A
git -c user.name=Test -c user.email=test@example.com commit -qm "Sample"
export BATFILES_VAR_SAMPLE_URL="$demo/repo"
cp -R examples/leaf "$demo/leaf"
export BATFILES_DIR="$demo/leaf"
run sync --dry-run
says "is not materialized"
run sync
models "$agent/defaults" model-a model-b model-c
models "$agent/literal" model-x
models "$agent/passed" model-a
run sync
silent

# Without machine data, `passed` has the including repository's own list.
rm "$BATFILES_CONFIG_DIR/data.toml"
run sync
models "$agent/passed" team-model-large

echo "All checks passed."
