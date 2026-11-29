#!/bin/bash
# Run only on a disposable, initialized Symfony appliance.
set -euo pipefail

UPDATER=/usr/local/bin/turnkey-symfony-update
fixture=$(mktemp -d /var/tmp/symfony-updater-test.XXXXXX)
trap 'rm -rf -- "$fixture"' EXIT
mkdir "$fixture/bin"

cat > "$fixture/bin/curl" <<'EOF'
#!/bin/bash
case ${SCENARIO:-} in
  invalid-release) printf '%s\n' '{"latest_patch_version":"8.0.0"}' ;;
  global-only) printf '%s\n' '{"latest_patch_version":"7.4.26"}' ;;
  *) printf '%s\n' '{"latest_patch_version":"7.4.25"}' ;;
esac
EOF
cat > "$fixture/bin/git" <<'EOF'
#!/bin/bash
case " $* " in
  *framework-bundle*)
    [[ ${SCENARIO:-} != network-error ]] || exit 1
    if [[ ${SCENARIO:-} = partial-network-error ]]; then
      printf '%s\n' '1111111111111111111111111111111111111111 refs/tags/v7.4.24'
      exit 1
    fi
    if [[ ${SCENARIO:-} = global-only ]]; then
      printf '%s\n' '9014dc179c0d9b91d86849e3318202b2a1e92353 refs/tags/v7.4.24'
    elif [[ ${SCENARIO:-} = downgrade ]]; then
      printf '%s\n' '1111111111111111111111111111111111111111 refs/tags/v7.4.17'
    else
      printf '%s\n' '1111111111111111111111111111111111111111 refs/tags/v7.4.24' \
        '2222222222222222222222222222222222222222 refs/tags/v7.4.24^{}' \
        '3333333333333333333333333333333333333333 refs/tags/v7.4.26'
    fi ;;
  *http-kernel*)
    [[ ${SCENARIO:-} != missing-kernel ]] || exit 0
    if [[ ${SCENARIO:-} = global-only ]]; then
      printf '%s\n' 'b510604a58547c9c28a599a16ad7ab0d8df64076 refs/tags/v7.4.25'
    else
      printf '%s\n' '4444444444444444444444444444444444444444 refs/tags/v7.4.25'
    fi ;;
  *) exit 1 ;;
esac
EOF
chmod 0755 "$fixture/bin/curl" "$fixture/bin/git"
export PATH="$fixture/bin:$PATH"

if [[ ${1:-} = --post-upgrade ]]; then
    output=$(SCENARIO=global-only "$UPDATER" --check)
    grep -Fxq 'installed_release=7.4.25' <<<"$output"
    grep -Fxq 'latest=7.4.26' <<<"$output"
    grep -Fxq 'status=update-available' <<<"$output"
    echo 'PASS: a new Symfony release remains visible when component tags do not change'
    exit 0
fi

output=$($UPDATER --check)
grep -Fxq 'latest=7.4.25' <<<"$output"
grep -Fxq 'bundle=7.4.24' <<<"$output"
grep -Fxq 'candidate=2222222222222222222222222222222222222222' <<<"$output"
grep -Fxq 'kernel=7.4.25' <<<"$output"
grep -Fxq 'kernel_commit=4444444444444444444444444444444444444444' <<<"$output"
grep -Fxq 'status=update-available' <<<"$output"
plan=$($UPDATER --apply --dry-run)
grep -Fxq 'bundle=7.4.24' <<<"$plan"
grep -Fxq 'kernel=7.4.25' <<<"$plan"

for scenario in invalid-release missing-kernel network-error partial-network-error downgrade; do
    if SCENARIO=$scenario "$UPDATER" --check >"$fixture/$scenario.out" 2>&1; then
        echo "Updater accepted invalid scenario: $scenario" >&2
        exit 1
    fi
done
echo 'PASS: separate component tags, peeled tag, bounds, missing tag and network failure'
