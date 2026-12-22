#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

[ $# -gt 0 ] || { echo "usage: just check-on HOST... (hosts: rex hosts)" >&2; exit 2; }
known=$(rex hosts --json | jq -r '.hosts[].host.label' | tr -d '\r')
hosts=()
for host in "$@"; do
    grep -qxF "$host" <<<"$known" || { echo "no Rex host called $host. Known: $(tr '\n' ' ' <<<"$known")" >&2; exit 2; }
    [[ " ${hosts[*]} " == *" $host "* ]] || hosts+=("$host")
done

main=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
repo=${main#"$HOME"/}
[ "$repo" != "$main" ] || { echo "the repo must be under your home folder" >&2; exit 2; }
name=$(basename "$main")
problems=
for path in $(git submodule status --recursive | awk '{print $2}'); do
    changes=$(git -C "$path" status --porcelain | grep -vE '^\?\? .*\.(so|dylib|dll|a|lib)$' || true)
    [ -z "$changes" ] || problems+="$path has changes that are not committed"$'\n'
    [ -n "$(git -C "$path" branch -r --contains HEAD)" ] || problems+="$path is at a commit no remote branch has: push it"$'\n'
done
[ -z "$problems" ] || { printf %s "$problems" >&2; echo "the other computer gets submodules from their remote, so it would check different code" >&2; exit 2; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
trap 'trap - INT TERM; kill 0' INT TERM

cp "$(git rev-parse --git-path index)" "$tmp/index"
GIT_INDEX_FILE=$tmp/index git add -A
tree=$(GIT_INDEX_FILE=$tmp/index git write-tree)
commit=$(git commit-tree "$tree" -p HEAD -m "check-on snapshot")
run=$(date +%s)-$$-$RANDOM
ref=refs/check-on/$run
git update-ref "$ref" "$commit"
base=$(git merge-base HEAD origin/HEAD 2>/dev/null || git merge-base HEAD '@{upstream}' 2>/dev/null || true)
git bundle create -q "$tmp/check-on.bundle" "$ref" ${base:+--not "$base"}
git update-ref -d "$ref"

{
    printf 'repo=%q name=%q commit=%q run=%q\n' "$repo" "$name" "$commit" "$run"
    cat <<'EOF'
set -eu
export GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -o BatchMode=yes'
main=$HOME/$repo
bundle=$main/.git/check-on-$run.bundle
ref=refs/check-on/$run
cache=${XDG_CACHE_HOME:-$HOME/.cache}/check-on/$name
lock=$cache.lock
mine=
cleanup() {
    rm -f "$bundle" "$main/.git/check-on-$run.sh"
    if [ -n "$mine" ]; then rm -rf "$lock"; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
mkdir -p "$(dirname "$cache")"
said=
until mkdir "$lock" 2>/dev/null; do
    if mkdir "$lock.reclaim" 2>/dev/null; then
        holder=$(cat "$lock/pid" 2>/dev/null || { sleep 2; cat "$lock/pid" 2>/dev/null; } || echo gone)
        kill -0 "$holder" 2>/dev/null || rm -rf "$lock"
        rmdir "$lock.reclaim"
    else
        find "$lock.reclaim" -maxdepth 0 -mmin +1 -exec rm -rf {} + 2>/dev/null || true
    fi
    [ -n "$said" ] || { echo "waiting for another check-on of $name on this computer"; said=1; }
    sleep 2
done
echo $$ >"$lock/pid"
mine=1
find "$main/.git" -maxdepth 1 -name 'check-on-*' -mmin +1440 -exec rm -f {} + 2>/dev/null || true
if ! git -C "$cache" rev-parse -q --verify HEAD >/dev/null 2>&1 || [ ! -d "$cache/.git" ]; then
    rm -rf "$cache"
    git clone -q --no-checkout "$main" "$cache"
fi
cd "$cache"
find .git -name '*.lock' -type f -exec rm -f {} + 2>/dev/null || true
git fetch -q --no-write-fetch-head origin '+refs/heads/*:refs/remotes/origin/*' '+refs/remotes/origin/*:refs/remotes/upstream/*' || true
if ! git fetch -q --no-write-fetch-head "$bundle" "$ref:$ref" 2>/dev/null; then
    git fetch -q --no-write-fetch-head "$(git -C "$main" remote get-url origin)" '+refs/heads/*:refs/remotes/github/*'
    git fetch -q --no-write-fetch-head "$bundle" "$ref:$ref"
fi
git checkout -q -f --detach "$commit"
git update-ref -d "$ref"
git clean -fdq
git submodule update -q --init --recursive --force
CHECK_ON_SOURCE=$main MISE_TRUSTED_CONFIG_PATHS=$cache just check
EOF
} >"$tmp/check-on.sh"

check() {
    local host=$1 out code=0 block screen ready
    if ! rex cp "$tmp/check-on.bundle" "$host:$repo/.git/check-on-$run.bundle" ||
        ! rex cp "$tmp/check-on.sh" "$host:$repo/.git/check-on-$run.sh"; then
        echo "FAIL on $host: could not copy the snapshot to ~/$repo/.git there"
        return 1
    fi
    out=$(rex -S "$host" run --wait --json --focus=false --keep-open --label "check $name" \
        -- sh -c "cd ~/$(printf %q "$repo") && exec \$(command -v caffeinate >/dev/null && echo caffeinate -i) sh .git/check-on-$run.sh" 2>"$tmp/$host.rex") || code=$?
    block=$(jq -rs '.[0].block_ids[0] // empty' <<<"$out" 2>/dev/null | tr -d '\r' || true)
    [ -n "$block" ] || { cat "$tmp/$host.rex"; echo "FAIL on $host: Rex did not start the check"; return 1; }
    screen=$(rex -S "$host" capture -b "$block" --trim --unwrap 2>/dev/null | tr -d '\r' || true)
    ready=$(grep '^ready' <<<"$screen" | tail -n 1 || true)
    if [ $code -eq 0 ] && [ -n "$ready" ]; then
        rex -S "$host" block close "$block" || true
        echo "ready on $host: $ready"
    else
        tail -n 20 <<<"$screen"
        echo "FAIL on $host (exit $code), its window stays open: rex -S $host capture -b $block"
        return 1
    fi
}

echo "checking $(git rev-parse --short "$commit") (HEAD $(git rev-parse --short HEAD) plus uncommitted files) on: ${hosts[*]}"
pids=()
for host in "${hosts[@]}"; do
    check "$host" >"$tmp/$host.log" 2>&1 &
    pids+=($!)
done
failed=0
for i in "${!pids[@]}"; do
    wait "${pids[$i]}" || failed=1
    cat "$tmp/${hosts[$i]}.log"
done
exit $failed
