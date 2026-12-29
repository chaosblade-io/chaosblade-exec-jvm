#!/usr/bin/env bash
# Copyright 2025 The ChaosBlade Authors
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
set -euo pipefail

# Run inside a disposable container, without any published ports.
sandbox=$1
release=$2
mode=${3:-fixed}
cp_dir=$(mktemp -d)
export HOME=$cp_dir
pid=
cleanup() {
  if [[ -n $pid ]]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  fi
}
trap cleanup EXIT

java -version
compiler=$(javac -version 2>&1)
if [[ $compiler == 'javac 1.8.'* ]]; then
  if [[ $release != 8 ]]; then
    printf 'JDK 8 javac cannot compile fixture for release %s\n' "$release" >&2
    exit 1
  fi
  compile_flags=(-source 1.8 -target 1.8)
else
  compile_flags=(--release "$release")
fi
javac "${compile_flags[@]}" -d "$cp_dir" "$(dirname "$0")/probe/Probe.java"
major=$(javap -verbose "$cp_dir/probe/Target.class" | awk '/major version:/ {print $3}')
printf 'class major version=%s (release=%s)\n' "$major" "$release"
[[ $major == "$((release + 44))" ]]
java -Duser.home="$HOME" -cp "$cp_dir" probe.Probe &
pid=$!
request() { java -cp "$cp_dir" probe.Probe "$1"; }
call=http://127.0.0.1:18080/call
api=http://127.0.0.1:13658/sandbox/jvm-it/module/http
assert_eq() {
  if [[ $1 != "$2" ]]; then
    printf 'expected: %s\nactual: %s\n' "$2" "$1" >&2
    exit 1
  fi
}
assert_receipt() {
  printf '%s\n' "$1"
  [[ $1 =~ \"code\"[[:space:]]*:[[:space:]]*$2[^0-9] ]]
  [[ $1 =~ \"success\"[[:space:]]*:[[:space:]]*$3 ]]
}
assert_hit_count() {
  local response
  response=$(request "$api/chaosblade/status?suid=$1")
  assert_receipt "$response" "$2" true
  [[ $response =~ \"result\"[[:space:]]*:[[:space:]]*\"$3\" ]]
}
for ((i = 0; i < 10; i++)); do
  if before=$(request "$call" 2>/dev/null); then break; fi
  sleep 0.2
done
assert_eq "${before:-}" NORMAL
printf 'before=%s\n' "$before"
if [[ $mode == cli ]]; then
  blade=$(realpath "$sandbox")/blade
  export CHAOSBLADE_DATAFILE_PATH="$cp_dir"
  create_with_cli() {
    local class=$1 method=$2
    shift 2
    "$blade" create jvm throwCustomException --pid "$pid" --javaHome "$JAVA_HOME" \
      --classname "probe.$class" --methodname "$method" --exception java.lang.RuntimeException \
      --exception-message integration-test "$@"
  }
  cli_id() {
    [[ $1 =~ \"code\"[[:space:]]*:[[:space:]]*$2[^0-9] ]] || return 1
    [[ $1 =~ \"result\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]] || return 1
    printf '%s' "${BASH_REMATCH[1]}"
  }
  receipt=$(create_with_cli Target call)
  printf 'create=%s\n' "$receipt"
  uid=$(cli_id "$receipt" 200)
  port=$(awk -F ';' '$1 == "chaosblade" {port = $4} END {print port}' "$HOME/.sandbox.token")
  [[ $port =~ ^[0-9]+$ ]]
  api=http://127.0.0.1:$port/sandbox/chaosblade/module/http
  during=$(request "$call")
  printf 'during=%s\n' "$during"
  assert_hit_count "$uid" 200 1
  assert_eq "$during" THREW:integration-test
  assert_receipt "$("$blade" destroy "$uid")" 200 true
  after=$(request "$call")
  printf 'after=%s\n' "$after"
  assert_eq "$after" NORMAL
  if receipt=$(create_with_cli Target absent --uid wrong-method 2>&1); then
    printf 'expected create to fail: %s\n' "$receipt" >&2
    exit 1
  fi
  assert_receipt "$receipt" 500 false
  assert_receipt "$(request "$api/chaosblade/status?suid=wrong-method")" 404 false
  assert_eq "$(request "$call")" NORMAL
  receipt=$(create_with_cli LateTarget call)
  printf 'pending=%s\n' "$receipt"
  uid=$(cli_id "$receipt" 202)
  receipt=$("$blade" status --type create --uid "$uid")
  printf 'status=%s\n' "$receipt"
  [[ $receipt =~ \"[Ss]tatus\"[[:space:]]*:[[:space:]]*\"Pending\" ]]
  assert_hit_count "$uid" 202 0
  assert_eq "$(request "$call/late")" THREW:integration-test
  assert_hit_count "$uid" 200 1
  assert_receipt "$("$blade" destroy "$uid")" 200 true
  assert_eq "$(request "$call/late")" NORMAL
  exit 0
fi
java -Duser.home="$HOME" -jar "$sandbox/lib/sandbox-core.jar" "$pid" "$sandbox/lib/sandbox-agent.jar" \
  "home=$sandbox;token=jvm-it;server.ip=127.0.0.1;server.port=13658;namespace=jvm-it"
request "$api/sandbox-module-mgr/active?ids=chaosblade"
create() {
  request "$api/chaosblade/create?suid=$1&target=jvm&action=throwCustomException&classname=probe.$2&methodname=$3&exception=java.lang.RuntimeException&exception-message=integration-test${4:-}"
}
if [[ $mode == legacy-rejected ]]; then
  assert_receipt "$(create unsupported Target call)" 500 false
  assert_receipt "$(request "$api/chaosblade/status?suid=unsupported")" 404 false
  assert_eq "$(request "$call")" NORMAL
  exit 0
fi
if [[ $mode == fixed ]]; then
  assert_receipt "$(create jvm-it Target call '&log-level=info&endpoint=callback')" 200 true
else
  assert_receipt "$(create jvm-it Target call)" 200 true
fi
during=$(request "$call")
printf 'during=%s\n' "$during"
if [[ $mode == baseline-unsupported ]]; then
  assert_eq "$during" NORMAL
  assert_hit_count jvm-it 200 0
else
  assert_eq "$during" THREW:integration-test
  assert_hit_count jvm-it 200 1
fi
assert_receipt "$(request "$api/chaosblade/destroy?suid=jvm-it")" 200 true
after=$(request "$call")
printf 'after=%s\n' "$after"
assert_eq "$after" NORMAL
if [[ $mode == fixed ]]; then
  assert_receipt "$(create wrong-method Target absent)" 500 false
  assert_receipt "$(request "$api/chaosblade/status?suid=wrong-method")" 404 false
  assert_eq "$(request "$call")" NORMAL
  assert_receipt "$(create late LateTarget call)" 202 true
  assert_hit_count late 202 0
  assert_eq "$(request "$call/late")" THREW:integration-test
  assert_hit_count late 200 1
  assert_receipt "$(request "$api/chaosblade/destroy?suid=late")" 200 true
  assert_eq "$(request "$call/late")" NORMAL
fi
