#!/usr/bin/env bats

load test_helper.bash

setup() {
  setup_artifact
  VERBOSE=false
}

@test "owner lists normalize case whitespace and duplicates" {
  require_function normalize_owners
  run normalize_owners 'Wesley-Dean, kdaweb, wesley-dean'
  [ "$status" -eq 0 ]
  [ "$output" = 'wesley-dean,kdaweb' ]
}

@test "owner lists reject empty and unsafe fields" {
  require_function normalize_owners
  local invalid
  for invalid in '' 'owner,' ',owner' 'owner,,other' 'owner,../other'; do
    run normalize_owners "$invalid"
    [ "$status" -eq 1 ]
  done
}

@test "multiple configured owners restrict qualified repository names" {
  require_function normalize_repository
  OWNER=wesley-dean,kdaweb
  run normalize_repository kdaweb/example
  [ "$status" -eq 0 ]
  [ "$output" = kdaweb/example ]
  run normalize_repository other/example
  [ "$status" -eq 1 ]
  run normalize_repository example
  [ "$status" -eq 2 ]
}

@test "both commands accept explicit discovery configuration" {
  require_function normalize_owners
  REPOSITORIES=()
  parse_options --discovery-unit pull-request \
    --owner wesley-dean,kdaweb --pr-author wesley-dean-agent
  [ "$DISCOVERY_UNIT" = pull-request ]
  [ "$OWNER" = wesley-dean,kdaweb ]
  [ "$PR_AUTHOR" = wesley-dean-agent ]
}

@test "PR discovery uses the appropriate qualifier without listing repositories" {
  require_function list_pull_requests
  OWNER=wesley-dean,kdaweb
  PR_AUTHOR=wesley-dean-agent
  DISCOVERY_UNIT=pull-request
  GIT_HOST=github.com
  gh() {
    case "$*" in
      *users/wesley-dean*) printf '%s\n' User ;;
      *users/kdaweb*) printf '%s\n' Organization ;;
      *'q=user:wesley-dean is:pr is:open author:wesley-dean-agent'*)
        printf '%s\n' 'wesley-dean/example#10'
        ;;
      *'q=org:kdaweb is:pr is:open author:wesley-dean-agent'*)
        printf '%s\n' 'kdaweb/example#20'
        ;;
      *) return 1 ;;
    esac
  }
  run discover_work
  [ "$status" -eq 0 ]
  [ "$output" = $'wesley-dean/example#10\nkdaweb/example#20' ]
}

@test "one failed owner does not hide successful discovery or its failure status" {
  require_function list_pull_requests
  OWNER=bad,good
  PR_AUTHOR=agent
  DISCOVERY_UNIT=pull-request
  GIT_HOST=github.com
  gh() {
    case "$*" in
      *users/bad*|*users/good*) printf '%s\n' User ;;
      *'q=user:bad '*) return 1 ;;
      *'q=user:good '*) printf '%s\n' 'good/repo#1' ;;
      *) return 1 ;;
    esac
  }
  run discover_work
  [ "$status" -eq 1 ]
  [[ "$output" == *'good/repo#1'* ]]
  [[ "$output" == *'search failed for bad'* ]]
}

@test "repository discovery continues across owners and retains lookup failure" {
  require_function list_repositories
  OWNER=bad,good
  DISCOVERY_UNIT=repository
  GIT_HOST=github.com
  REPO_LIMIT=100
  INCLUDE_ARCHIVED=false
  INCLUDE_FORKS=false
  BRANCH_PATTERN_LIST=('agent/*')
  gh() {
    case "$*" in
      'repo list bad '*) return 1 ;;
      'repo list good '*) printf '%s\n' good/repo ;;
      *) return 1 ;;
    esac
  }
  repository_has_matching_branch() { return 0; }
  run discover_work
  [ "$status" -eq 1 ]
  [[ "$output" == *'good/repo'* ]]
  [[ "$output" == *'enumerate repositories for bad'* ]]
}

@test "PR discovery with no candidates emits nothing successfully" {
  require_function list_pull_requests
  OWNER=example
  PR_AUTHOR=agent
  GIT_HOST=github.com
  gh() {
    case "$*" in
      *users/example*) printf '%s\n' User ;;
      *search/issues*) return 0 ;;
      *) return 1 ;;
    esac
  }
  run list_pull_requests example
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "candidate input rejects malformed and out-of-scope PR identifiers" {
  require_function prepare_pull_requests
  OWNER=example,other
  REPOSITORIES=('example/repo#7' 'outside/repo#8')
  run prepare_pull_requests
  [ "$status" -eq 1 ]
  REPOSITORIES=('example/repo#7' 'example/repo#0')
  run prepare_pull_requests
  [ "$status" -eq 1 ]
  REPOSITORIES=('example/repo')
  run prepare_pull_requests
  [ "$status" -eq 1 ]
}

@test "candidate input deduplicates repository and PR number" {
  require_function prepare_pull_requests
  OWNER=example,other
  REPOSITORIES=('example/repo#7' 'Example/Repo#7' 'other/repo#8')
  prepare_pull_requests
  [ "${#REPOSITORIES[@]}" -eq 2 ]
  [ "${REPOSITORIES[0]}" = 'example/repo#7' ]
  [ "${REPOSITORIES[1]}" = 'other/repo#8' ]
}

@test "signer processes only eligible same-repository PR heads and deduplicates" {
  require_function process_pull_requests
  REPOSITORIES=('example/repo#1' 'example/repo#2' 'example/repo#3'
    'example/repo#4' 'example/repo#5' 'example/repo#6')
  PR_AUTHOR=agent
  GIT_HOST=github.com
  INCLUDE_ARCHIVED=false
  INCLUDE_FORKS=false
  BRANCH_PATTERN_LIST=('agent/*')
  FAILED_BRANCHES=0
  local sha=0123456789012345678901234567890123456789
  gh() {
    local state=open author=agent head=example/repo branch=agent/selected
    case "$*" in
      *pulls/1*|*pulls/2*) ;;
      *pulls/3*) head=other/repo ;;
      *pulls/4*) author=other-agent ;;
      *pulls/5*) branch=renovate/other ;;
      *pulls/6*) state=closed ;;
      *) return 1 ;;
    esac
    printf '%s\n' "$state" "$author" example/repo "$head" \
      "$branch" "$sha" false false
  }
  process_repository() { printf 'SELECTED %s %s %s\n' "$@"; }
  process_pull_requests >"$BATS_TEST_TMPDIR/selected"
  [ "$FAILED_BRANCHES" -eq 0 ]
  [ "$(grep -c '^SELECTED ' "$BATS_TEST_TMPDIR/selected")" -eq 1 ]
  grep -Fxq "SELECTED example/repo agent/selected $sha" "$BATS_TEST_TMPDIR/selected"
}

@test "failed PR metadata lookup contributes a genuine signing failure" {
  require_function process_pull_requests
  REPOSITORIES=('example/repo#1')
  GIT_HOST=github.com
  FAILED_BRANCHES=0
  gh() { return 1; }
  process_repository() { return 99; }
  process_pull_requests
  [ "$FAILED_BRANCHES" -eq 1 ]
}

prepare_pr_cli_fixture() {
  local root="$1"
  mkdir -p "$root/bin"
  make_temp_repo "$root" repo
  (
    cd "$root/work"
    git checkout --quiet -b agent/selected
    git -c commit.gpgsign=false commit --quiet --allow-empty -m selected
    git push --quiet origin agent/selected
    git checkout --quiet main
    git checkout --quiet -b agent/unrelated
    git -c commit.gpgsign=false commit --quiet --allow-empty -m unrelated
    git push --quiet origin agent/unrelated
  )
  ssh-keygen -q -t ed25519 -N '' -f "$root/key"
  export RAC_TEST_GIT RAC_TEST_REMOTE RAC_TEST_PR_SHA
  RAC_TEST_GIT="$(command -v git)"
  RAC_TEST_REMOTE="$root/repo.git"
  RAC_TEST_PR_SHA="$(git --git-dir="$RAC_TEST_REMOTE" rev-parse agent/selected)"
  cat >"$root/bin/git" <<'GIT'
#!/usr/bin/env bash
exec "$RAC_TEST_GIT" -c \
  "url.${RAC_TEST_REMOTE}.insteadOf=git@rac.invalid:example/repo.git" "$@"
GIT
  cat >"$root/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$*" in
  *repos/example/repo/pulls/7*)
    printf '%s\n' open agent example/repo example/repo \
      agent/selected "$RAC_TEST_PR_SHA" false false
    ;;
  *) exit 1 ;;
esac
GH
  chmod +x "$root/bin/git" "$root/bin/gh"
}

run_pr_cli() {
  local root="$1"
  shift
  run env PATH="$root/bin:$PATH" "$RAC_ARTIFACT" \
    --discovery-unit pull-request --owner example,other \
    --git-transport ssh --git-host rac.invalid --git-user git \
    --agent-name 'Test Agent' --agent-email agent@example.test \
    --signing-key "$root/key" --dry-run "$@" </dev/null
}

@test "PR mode public executable inspects only the exact selected branch" {
  require_function process_pull_requests
  root="$BATS_TEST_TMPDIR/selected"
  prepare_pr_cli_fixture "$root"
  run_pr_cli "$root" --pr-author agent 'example/repo#7'
  [ "$status" -eq 0 ]
  [[ "$output" == *WOULD_SIGN* ]]
  [[ "$output" == *agent/selected* ]]
  [[ "$output" != *agent/unrelated* ]]
  [ "$(git --git-dir="$RAC_TEST_REMOTE" rev-parse agent/selected)" = "$RAC_TEST_PR_SHA" ]
}

@test "PR mode public executable skips a stale head before clone" {
  require_function process_pull_requests
  root="$BATS_TEST_TMPDIR/stale"
  prepare_pr_cli_fixture "$root"
  RAC_TEST_PR_SHA=0123456789012345678901234567890123456789
  run_pr_cli "$root" --pr-author agent 'example/repo#7'
  [ "$status" -eq 0 ]
  [[ "$output" == *RACE_SKIPPED* ]]
  [[ "$output" != *WOULD_SIGN* ]]
}

@test "PR mode accepts an empty queue but rejects multiple authors" {
  require_function process_pull_requests
  root="$BATS_TEST_TMPDIR/empty"
  prepare_pr_cli_fixture "$root"
  run_pr_cli "$root" --pr-author agent
  [ "$status" -eq 0 ]
  [[ "$output" == *'No pull requests supplied'* ]]
  run_pr_cli "$root" --pr-author agent,other-agent
  [ "$status" -eq 1 ]
  [[ "$output" == *'PR_AUTHOR must be one'* ]]
}
