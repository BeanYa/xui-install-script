#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/install-3x-ui.sh"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  [[ "$haystack" == *"$needle"* ]] || fail "expected output to contain: $needle"
}

fresh_tmp() {
  mktemp -d "$TMP_DIR/case.XXXXXX"
}

test_dry_run_renders_install_and_setting_commands() {
  local out
  out="$("$SCRIPT" --dry-run \
    --user admin \
    --pwd 'secret-pass' \
    --port 11443 \
    --web-base-path /beanui/ \
    --domain panel.example.com \
    --no-install)"

  assert_contains "$out" "[dry-run] /usr/local/x-ui/x-ui setting"
  assert_contains "$out" "-username admin"
  assert_contains "$out" "-password secret-pass"
  assert_contains "$out" "-port 11443"
  assert_contains "$out" "-webBasePath /beanui/"
  assert_contains "$out" "No reusable certificate found for panel.example.com"
}

test_certificate_discovery_uses_letsencrypt_layout() {
  local case_dir
  case_dir="$(fresh_tmp)"
  mkdir -p "$case_dir/etc/letsencrypt/live/panel.example.com"
  touch "$case_dir/etc/letsencrypt/live/panel.example.com/fullchain.pem"
  touch "$case_dir/etc/letsencrypt/live/panel.example.com/privkey.pem"

  local out
  out="$("$SCRIPT" --dry-run --no-install \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path /panel/ \
    --domain panel.example.com \
    --cert-search-root "$case_dir")"

  assert_contains "$out" "-cert $case_dir/etc/letsencrypt/live/panel.example.com/fullchain.pem"
  assert_contains "$out" "-key $case_dir/etc/letsencrypt/live/panel.example.com/privkey.pem"
}

test_certificate_discovery_uses_acme_sh_ecc_layout() {
  local case_dir
  case_dir="$(fresh_tmp)"
  mkdir -p "$case_dir/root/.acme.sh/acme.example.com_ecc"
  touch "$case_dir/root/.acme.sh/acme.example.com_ecc/fullchain.cer"
  touch "$case_dir/root/.acme.sh/acme.example.com_ecc/acme.example.com.key"

  local out
  out="$("$SCRIPT" --dry-run --no-install \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path /panel/ \
    --domain acme.example.com \
    --cert-search-root "$case_dir")"

  assert_contains "$out" "-cert $case_dir/root/.acme.sh/acme.example.com_ecc/fullchain.cer"
  assert_contains "$out" "-key $case_dir/root/.acme.sh/acme.example.com_ecc/acme.example.com.key"
}

test_reuse_domain_discovers_first_certificate_and_uses_it_as_panel_domain() {
  local case_dir
  case_dir="$(fresh_tmp)"
  mkdir -p "$case_dir/etc/letsencrypt/live/first.example.com"
  touch "$case_dir/etc/letsencrypt/live/first.example.com/fullchain.pem"
  touch "$case_dir/etc/letsencrypt/live/first.example.com/privkey.pem"

  local out
  out="$("$SCRIPT" --dry-run --no-install \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path /panel/ \
    --domain panel.example.com \
    --reuse-domain \
    --cert-search-root "$case_dir")"

  assert_contains "$out" "Reusing certificate for first.example.com"
  assert_contains "$out" "Panel URL: https://first.example.com:11443/panel/"
  assert_contains "$out" "-cert $case_dir/etc/letsencrypt/live/first.example.com/fullchain.pem"
  assert_contains "$out" "-key $case_dir/etc/letsencrypt/live/first.example.com/privkey.pem"
}

test_reuse_domain_no_longer_accepts_value() {
  if "$SCRIPT" --dry-run --no-install \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path /panel/ \
    --domain panel.example.com \
    --reuse-domain other.example.com >/tmp/xui-install-reuse-value.out 2>&1; then
    fail "reuse-domain with a value should fail"
  fi
  grep -Fq 'unknown option: other.example.com' /tmp/xui-install-reuse-value.out \
    || fail "missing reuse-domain value rejection message"
}

test_dry_run_renders_install_command_when_enabled() {
  local out
  out="$("$SCRIPT" --dry-run \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path /panel/ \
    --domain panel.example.com)"

  assert_contains "$out" "[dry-run] bash <(curl -Ls"
  assert_contains "$out" "https://raw.githubusercontent.com/MHSanaei/3x-ui/master/install.sh"
}

test_dry_run_renders_api_token_when_supplied() {
  local out
  out="$("$SCRIPT" --dry-run --no-install \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path /panel/ \
    --domain panel.example.com \
    --api-token token-123)"

  assert_contains "$out" "-apiToken token-123"
}

test_dry_run_rejects_invalid_web_base_path() {
  if "$SCRIPT" --dry-run --no-install \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path beanui \
    --domain panel.example.com >/tmp/xui-install-invalid.out 2>&1; then
    fail "invalid web base path should fail"
  fi
  grep -Fq 'web base path must start and end with /' /tmp/xui-install-invalid.out \
    || fail "missing invalid web base path message"
}

main() {
  test_dry_run_renders_install_and_setting_commands
  test_certificate_discovery_uses_letsencrypt_layout
  test_certificate_discovery_uses_acme_sh_ecc_layout
  test_reuse_domain_discovers_first_certificate_and_uses_it_as_panel_domain
  test_reuse_domain_no_longer_accepts_value
  test_dry_run_renders_install_command_when_enabled
  test_dry_run_renders_api_token_when_supplied
  test_dry_run_rejects_invalid_web_base_path
  echo "All tests passed"
}

main "$@"
