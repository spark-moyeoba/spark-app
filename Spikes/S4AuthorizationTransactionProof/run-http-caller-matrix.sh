#!/bin/sh

set -eu
umask 077

spike_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cli=${MOYEBA_SUPABASE_CLI:-supabase}
temp_dir=$(mktemp -d "${TMPDIR:-/tmp}/moyeoba-s4-http.XXXXXX")

api_url=""
anon_key=""
service_role_key=""
user_a_id=""
user_b_id=""
user_c_id=""
group_a_id=$(uuidgen | tr '[:upper:]' '[:lower:]')
group_b_id=$(uuidgen | tr '[:upper:]' '[:lower:]')
operation_a=$(uuidgen | tr '[:upper:]' '[:lower:]')
operation_b=$(uuidgen | tr '[:upper:]' '[:lower:]')
run_id=$(uuidgen | tr -d '-' | tr '[:upper:]' '[:lower:]')
password="S4-local-only-${run_id}Aa1!"

cleanup() {
  if [ -n "$api_url" ] && [ -n "$service_role_key" ]; then
    if [ -n "$group_a_id" ] && [ -n "$group_b_id" ]; then
      curl -sS -o /dev/null \
        -X POST "$api_url/rest/v1/rpc/s4_test_cleanup" \
        -H "apikey: $service_role_key" \
        -H "Authorization: Bearer $service_role_key" \
        -H 'Content-Profile: api' \
        -H 'Content-Type: application/json' \
        -d "{\"p_group_a\":\"$group_a_id\",\"p_group_b\":\"$group_b_id\"}" || true
    fi
    for user_id in "$user_a_id" "$user_b_id" "$user_c_id"; do
      if [ -n "$user_id" ]; then
        curl -sS -o /dev/null \
          -X DELETE "$api_url/auth/v1/admin/users/$user_id" \
          -H "apikey: $service_role_key" \
          -H "Authorization: Bearer $service_role_key" || true
      fi
    done
  fi
  rm -rf "$temp_dir"
}
trap cleanup EXIT HUP INT TERM

fail() {
  echo "S4 HTTP caller matrix failed: $1" >&2
  exit 1
}

assert_status() {
  actual=$1
  expected=$2
  label=$3
  case ",$expected," in
    *,"$actual",*) ;;
    *) fail "$label returned HTTP $actual; expected one of $expected" ;;
  esac
}

status_json=$("$cli" status --workdir "$spike_dir" -o json 2>/dev/null)
api_url=$(printf '%s' "$status_json" | jq -er '.API_URL')
anon_key=$(printf '%s' "$status_json" | jq -er '.ANON_KEY')
service_role_key=$(printf '%s' "$status_json" | jq -er '.SERVICE_ROLE_KEY')

create_user() {
  label=$1
  response_path=$2
  email="s4-${label}-${run_id}@example.com"
  status=$(curl -sS -o "$response_path" -w '%{http_code}' \
    -X POST "$api_url/auth/v1/admin/users" \
    -H "apikey: $service_role_key" \
    -H "Authorization: Bearer $service_role_key" \
    -H 'Content-Type: application/json' \
    -d "{\"email\":\"$email\",\"password\":\"$password\",\"email_confirm\":true}")
  assert_status "$status" "200" "create local Auth user $label"
  jq -er '.id' "$response_path"
}

sign_in() {
  label=$1
  response_path=$2
  email="s4-${label}-${run_id}@example.com"
  status=$(curl -sS -o "$response_path" -w '%{http_code}' \
    -X POST "$api_url/auth/v1/token?grant_type=password" \
    -H "apikey: $anon_key" \
    -H 'Content-Type: application/json' \
    -d "{\"email\":\"$email\",\"password\":\"$password\"}")
  assert_status "$status" "200" "sign in local Auth user $label"
  jq -er '.access_token' "$response_path"
}

user_a_id=$(create_user a "$temp_dir/user-a.json")
user_b_id=$(create_user b "$temp_dir/user-b.json")
user_c_id=$(create_user c "$temp_dir/user-c.json")
token_a=$(sign_in a "$temp_dir/session-a.json")
token_b=$(sign_in b "$temp_dir/session-b.json")
token_c=$(sign_in c "$temp_dir/session-c.json")

status=$(curl -sS -o "$temp_dir/setup.json" -w '%{http_code}' \
  -X POST "$api_url/rest/v1/rpc/s4_test_setup" \
  -H "apikey: $service_role_key" \
  -H "Authorization: Bearer $service_role_key" \
  -H 'Content-Profile: api' \
  -H 'Content-Type: application/json' \
  -d "{\"p_group_a\":\"$group_a_id\",\"p_group_b\":\"$group_b_id\",\"p_user_a\":\"$user_a_id\",\"p_user_b\":\"$user_b_id\",\"p_user_c\":\"$user_c_id\"}")
assert_status "$status" "200,204" "service-only setup"

fixed_now="2026-08-27T09:00:00+00:00"
status=$(curl -sS -o "$temp_dir/clock-service.json" -w '%{http_code}' \
  -X POST "$api_url/rest/v1/rpc/s4_set_test_clock" \
  -H "apikey: $service_role_key" \
  -H "Authorization: Bearer $service_role_key" \
  -H 'Content-Profile: api' \
  -H 'Content-Type: application/json' \
  -d "{\"p_fixed_now\":\"$fixed_now\"}")
assert_status "$status" "200,204" "service-only fixed clock"

status=$(curl -sS -o "$temp_dir/groups-a.json" -w '%{http_code}' \
  "$api_url/rest/v1/s4_group_projection?select=group_id,name&order=group_id" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_a" \
  -H 'Accept-Profile: api')
assert_status "$status" "200" "authenticated own-scope projection read"
[ "$(jq -r 'length' "$temp_dir/groups-a.json")" = "1" ] || fail "user A projection did not contain exactly one group"
[ "$(jq -r '.[0].group_id' "$temp_dir/groups-a.json")" = "$group_a_id" ] || fail "user A projection exposed the wrong group"

status=$(curl -sS -o "$temp_dir/groups-c.json" -w '%{http_code}' \
  "$api_url/rest/v1/s4_group_projection?select=group_id,name&order=group_id" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_c" \
  -H 'Accept-Profile: api')
assert_status "$status" "200" "authenticated cross-scope projection read"
[ "$(jq -r 'length' "$temp_dir/groups-c.json")" = "1" ] || fail "user C projection did not contain exactly one group"
[ "$(jq -r '.[0].group_id' "$temp_dir/groups-c.json")" = "$group_b_id" ] || fail "user C projection exposed another group's row"

status=$(curl -sS -o "$temp_dir/groups-anon.json" -w '%{http_code}' \
  "$api_url/rest/v1/s4_group_projection?select=group_id" \
  -H "apikey: $anon_key" \
  -H 'Accept-Profile: api')
assert_status "$status" "401,403" "anon group projection read"

status=$(curl -sS -o "$temp_dir/reservations-anon.json" -w '%{http_code}' \
  "$api_url/rest/v1/s4_reservation_projection?select=group_id" \
  -H "apikey: $anon_key" \
  -H 'Accept-Profile: api')
assert_status "$status" "401,403" "anon reservation projection read"

status=$(curl -sS -o "$temp_dir/private-read.json" -w '%{http_code}' \
  "$api_url/rest/v1/s4_groups?select=id" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_a" \
  -H 'Accept-Profile: private')
assert_status "$status" "406" "non-exposed private schema read route"

status=$(curl -sS -o "$temp_dir/private-write.json" -w '%{http_code}' \
  -X POST "$api_url/rest/v1/s4_groups" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_a" \
  -H 'Content-Profile: private' \
  -H 'Content-Type: application/json' \
  -d "{\"id\":\"$(uuidgen | tr '[:upper:]' '[:lower:]')\",\"name\":\"forbidden\"}")
assert_status "$status" "406" "non-exposed private base-table DML"

status=$(curl -sS -o "$temp_dir/clock-authenticated.json" -w '%{http_code}' \
  -X POST "$api_url/rest/v1/rpc/s4_set_test_clock" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_a" \
  -H 'Content-Profile: api' \
  -H 'Content-Type: application/json' \
  -d '{"p_fixed_now":"2030-01-01T00:00:00Z"}')
assert_status "$status" "401,403" "authenticated test-clock control"

status=$(curl -sS -o "$temp_dir/clock-anon.json" -w '%{http_code}' \
  -X POST "$api_url/rest/v1/rpc/s4_set_test_clock" \
  -H "apikey: $anon_key" \
  -H 'Content-Profile: api' \
  -H 'Content-Type: application/json' \
  -d '{"p_fixed_now":"2030-01-01T00:00:00Z"}')
assert_status "$status" "401,403" "anon test-clock control"

status=$(curl -sS -o "$temp_dir/forged-actor.json" -w '%{http_code}' \
  -X POST "$api_url/rest/v1/rpc/s4_reserve_slot" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_a" \
  -H 'Content-Profile: api' \
  -H 'Content-Type: application/json' \
  -d "{\"p_group_id\":\"$group_a_id\",\"p_operation_key\":\"$operation_a\",\"p_actor_id\":\"$user_c_id\"}")
assert_status "$status" "400,404" "forged actor request body"

status=$(curl -sS -o "$temp_dir/unauthorized-mutation.json" -w '%{http_code}' \
  -X POST "$api_url/rest/v1/rpc/s4_reserve_slot" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_c" \
  -H 'Content-Profile: api' \
  -H 'Content-Type: application/json' \
  -d "{\"p_group_id\":\"$group_a_id\",\"p_operation_key\":\"$operation_b\"}")
assert_status "$status" "401,403" "out-of-scope mutation"

status=$(curl -sS -o "$temp_dir/reservations-before.json" -w '%{http_code}' \
  "$api_url/rest/v1/s4_reservation_projection?group_id=eq.$group_a_id" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_a" \
  -H 'Accept-Profile: api')
assert_status "$status" "200" "state after denied mutations"
[ "$(jq -r 'length' "$temp_dir/reservations-before.json")" = "0" ] || fail "a denied mutation changed state"

curl -sS -o "$temp_dir/race-a.json" -w '%{http_code}' \
  -X POST "$api_url/rest/v1/rpc/s4_reserve_slot" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_a" \
  -H 'Content-Profile: api' \
  -H 'Content-Type: application/json' \
  -d "{\"p_group_id\":\"$group_a_id\",\"p_operation_key\":\"$operation_a\"}" \
  > "$temp_dir/race-a.code" &
pid_a=$!

curl -sS -o "$temp_dir/race-b.json" -w '%{http_code}' \
  -X POST "$api_url/rest/v1/rpc/s4_reserve_slot" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_b" \
  -H 'Content-Profile: api' \
  -H 'Content-Type: application/json' \
  -d "{\"p_group_id\":\"$group_a_id\",\"p_operation_key\":\"$operation_b\"}" \
  > "$temp_dir/race-b.code" &
pid_b=$!

wait "$pid_a"
wait "$pid_b"
code_a=$(sed -n '1p' "$temp_dir/race-a.code")
code_b=$(sed -n '1p' "$temp_dir/race-b.code")

if [ "$code_a,$code_b" != "200,409" ] && [ "$code_a,$code_b" != "409,200" ]; then
  fail "concurrent RPC results were $code_a and $code_b instead of one 200 and one 409"
fi

status=$(curl -sS -o "$temp_dir/reservations-after.json" -w '%{http_code}' \
  "$api_url/rest/v1/s4_reservation_projection?group_id=eq.$group_a_id" \
  -H "apikey: $anon_key" \
  -H "Authorization: Bearer $token_a" \
  -H 'Accept-Profile: api')
assert_status "$status" "200" "state after concurrent RPCs"
[ "$(jq -r 'length' "$temp_dir/reservations-after.json")" = "1" ] || fail "concurrent RPCs did not converge to one reservation"
[ "$(jq -r '.[0].effect_count' "$temp_dir/reservations-after.json")" = "1" ] || fail "the losing transaction's prior side effect was not rolled back"
[ "$(jq -r '.[0].reserved_at' "$temp_dir/reservations-after.json")" = "$fixed_now" ] || fail "the mutation did not use the fixed logical time"
[ "$(jq -r '.[0].expires_at' "$temp_dir/reservations-after.json")" = "2026-08-27T10:00:00+00:00" ] || fail "the deterministic expiry was incorrect"

winner_actor=$(jq -r '.[0].actor_id' "$temp_dir/reservations-after.json")
winner_operation=$(jq -r '.[0].operation_key' "$temp_dir/reservations-after.json")
if [ "$winner_actor,$winner_operation" != "$user_a_id,$operation_a" ] && \
   [ "$winner_actor,$winner_operation" != "$user_b_id,$operation_b" ]; then
  fail "the stored actor was not derived from the successful authenticated session"
fi

echo "S4 HTTP caller matrix: PASS"
