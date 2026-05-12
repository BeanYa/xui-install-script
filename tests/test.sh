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
  mkdir -p "$TMP_DIR/etc/letsencrypt/live/panel.example.com"
  touch "$TMP_DIR/etc/letsencrypt/live/panel.example.com/fullchain.pem"
  touch "$TMP_DIR/etc/letsencrypt/live/panel.example.com/privkey.pem"

  local out
  out="$("$SCRIPT" --dry-run --no-install \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path /panel/ \
    --domain panel.example.com \
    --cert-search-root "$TMP_DIR")"

  assert_contains "$out" "-cert $TMP_DIR/etc/letsencrypt/live/panel.example.com/fullchain.pem"
  assert_contains "$out" "-key $TMP_DIR/etc/letsencrypt/live/panel.example.com/privkey.pem"
}

test_certificate_discovery_uses_acme_sh_ecc_layout() {
  mkdir -p "$TMP_DIR/root/.acme.sh/acme.example.com_ecc"
  touch "$TMP_DIR/root/.acme.sh/acme.example.com_ecc/fullchain.cer"
  touch "$TMP_DIR/root/.acme.sh/acme.example.com_ecc/acme.example.com.key"

  local out
  out="$("$SCRIPT" --dry-run --no-install \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path /panel/ \
    --domain acme.example.com \
    --cert-search-root "$TMP_DIR")"

  assert_contains "$out" "-cert $TMP_DIR/root/.acme.sh/acme.example.com_ecc/fullchain.cer"
  assert_contains "$out" "-key $TMP_DIR/root/.acme.sh/acme.example.com_ecc/acme.example.com.key"
}

test_reuse_domain_uses_different_certificate_domain() {
  mkdir -p "$TMP_DIR/etc/letsencrypt/live/reuse.example.com"
  touch "$TMP_DIR/etc/letsencrypt/live/reuse.example.com/fullchain.pem"
  touch "$TMP_DIR/etc/letsencrypt/live/reuse.example.com/privkey.pem"

  local out
  out="$("$SCRIPT" --dry-run --no-install \
    --user admin \
    --pwd secret \
    --port 11443 \
    --web-base-path /panel/ \
    --domain panel.example.com \
    --reuse-domain reuse.example.com \
    --cert-search-root "$TMP_DIR")"

  assert_contains "$out" "Reusing certificate for reuse.example.com"
  assert_contains "$out" "Panel URL: https://panel.example.com:11443/panel/"
  assert_contains "$out" "-cert $TMP_DIR/etc/letsencrypt/live/reuse.example.com/fullchain.pem"
  assert_contains "$out" "-key $TMP_DIR/etc/letsencrypt/live/reuse.example.com/privkey.pem"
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
  test_reuse_domain_uses_different_certificate_domain
  test_dry_run_renders_install_command_when_enabled
  test_dry_run_renders_api_token_when_supplied
  test_dry_run_rejects_invalid_web_base_path
  echo "All tests passed"
}

main "$@"
