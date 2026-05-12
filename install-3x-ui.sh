#!/usr/bin/env bash
set -euo pipefail

DEFAULT_INSTALL_URL="https://raw.githubusercontent.com/MHSanaei/3x-ui/master/install.sh"
XUI_BIN="/usr/local/x-ui/x-ui"

USERNAME=""
PASSWORD=""
PANEL_PORT=""
WEB_BASE_PATH=""
DOMAIN=""
REUSE_DOMAIN=0
CERT_DOMAIN=""
API_TOKEN=""
INSTALL_URL="$DEFAULT_INSTALL_URL"
CERT_SEARCH_ROOT=""
DRY_RUN=0
RUN_INSTALL=1

usage() {
  cat <<'USAGE'
Usage:
  bash install-3x-ui.sh --user USER --pwd PASS --port PORT --web-base-path /path/ --domain panel.example.com [options]

Options:
  --user USER               Panel username.
  --pwd PASS                Panel password.
  --port PORT               Panel HTTPS port.
  --web-base-path PATH      3x-ui web base path. Must start and end with "/", for example /panel/.
  --domain DOMAIN           Domain used for the panel access URL unless --reuse-domain finds a certificate domain.
  --reuse-domain            Reuse the first certificate found in common paths and use its domain for panel settings.
  --api-token TOKEN         Optional 3x-ui API token to set when supported by the installed binary.
  --install-url URL         Override the official 3x-ui install.sh URL.
  --cert-search-root DIR    Prefix for certificate discovery. Mainly useful for tests.
  --no-install              Skip running the upstream install script and only apply settings.
  --dry-run                 Print commands instead of executing them.
  -h, --help                Show this help.

The script reuses existing Let's Encrypt/acme.sh certificates. It does not request new certificates.
USAGE
}

die() {
  echo "Error: $*" >&2
  exit 1
}

log() {
  echo "==> $*"
}

quote_arg() {
  printf '%q' "$1"
}

render_command() {
  local rendered=""
  local arg
  for arg in "$@"; do
    if [[ -n "$rendered" ]]; then
      rendered+=" "
    fi
    rendered+="$(quote_arg "$arg")"
  done
  printf '%s\n' "$rendered"
}

run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] $(render_command "$@")"
  else
    "$@"
  fi
}

run_install_script() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] bash <(curl -Ls $(quote_arg "$INSTALL_URL"))"
  else
    bash <(curl -Ls "$INSTALL_URL")
  fi
}

normalize_root_path() {
  local path="$1"
  if [[ -z "$path" ]]; then
    printf ''
    return
  fi
  path="${path%/}"
  printf '%s' "$path"
}

prefixed_path() {
  local root
  root="$(normalize_root_path "$CERT_SEARCH_ROOT")"
  if [[ -z "$root" ]]; then
    printf '%s' "$1"
  else
    printf '%s%s' "$root" "$1"
  fi
}

file_pair_exists() {
  [[ -f "$1" && -f "$2" ]]
}

domain_from_letsencrypt_path() {
  local path="$1"
  local domain
  domain="$(basename "$(dirname "$path")")"
  domain="${domain%-0001}"
  printf '%s' "$domain"
}

domain_from_acme_path() {
  local path="$1"
  local domain
  domain="$(basename "$(dirname "$path")")"
  domain="${domain%_ecc}"
  printf '%s' "$domain"
}

find_first_certificate_pair() {
  local root
  root="$(normalize_root_path "$CERT_SEARCH_ROOT")"

  local live_root="${root}/etc/letsencrypt/live"
  local cert key domain
  if [[ -d "$live_root" ]]; then
    while IFS= read -r -d '' cert; do
      key="$(dirname "$cert")/privkey.pem"
      if file_pair_exists "$cert" "$key"; then
        domain="$(domain_from_letsencrypt_path "$cert")"
        printf '%s|%s|%s' "$domain" "$cert" "$key"
        return 0
      fi
    done < <(find "$live_root" -mindepth 2 -maxdepth 2 -type f -name fullchain.pem -print0 2>/dev/null | sort -z)
  fi

  local acme_roots=("${root}/root/.acme.sh")
  if [[ -n "${HOME:-}" ]]; then
    acme_roots+=("$HOME/.acme.sh")
  fi

  local acme_root
  for acme_root in "${acme_roots[@]}"; do
    if [[ -d "$acme_root" ]]; then
      while IFS= read -r -d '' cert; do
        domain="$(domain_from_acme_path "$cert")"
        key="$(dirname "$cert")/$domain.key"
        if file_pair_exists "$cert" "$key"; then
          printf '%s|%s|%s' "$domain" "$cert" "$key"
          return 0
        fi
      done < <(find "$acme_root" -mindepth 2 -maxdepth 2 -type f -name fullchain.cer -print0 2>/dev/null | sort -z)
    fi
  done

  return 1
}

find_certificate_pair() {
  local domain="$1"
  local cert key
  local candidates=()

  candidates+=("$(prefixed_path "/etc/letsencrypt/live/$domain/fullchain.pem")|$(prefixed_path "/etc/letsencrypt/live/$domain/privkey.pem")")
  candidates+=("$(prefixed_path "/etc/letsencrypt/live/$domain-0001/fullchain.pem")|$(prefixed_path "/etc/letsencrypt/live/$domain-0001/privkey.pem")")
  candidates+=("$(prefixed_path "/root/.acme.sh/${domain}_ecc/fullchain.cer")|$(prefixed_path "/root/.acme.sh/${domain}_ecc/${domain}.key")")
  candidates+=("$(prefixed_path "/root/.acme.sh/${domain}/fullchain.cer")|$(prefixed_path "/root/.acme.sh/${domain}/${domain}.key")")

  if [[ -n "${HOME:-}" ]]; then
    candidates+=("$HOME/.acme.sh/${domain}_ecc/fullchain.cer|$HOME/.acme.sh/${domain}_ecc/${domain}.key")
    candidates+=("$HOME/.acme.sh/${domain}/fullchain.cer|$HOME/.acme.sh/${domain}/${domain}.key")
  fi

  local pair
  for pair in "${candidates[@]}"; do
    cert="${pair%%|*}"
    key="${pair#*|}"
    if file_pair_exists "$cert" "$key"; then
      printf '%s|%s' "$cert" "$key"
      return 0
    fi
  done

  return 1
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --user|--username)
        [[ $# -ge 2 ]] || die "$1 requires a value"
        USERNAME="$2"
        shift 2
        ;;
      --pwd|--password)
        [[ $# -ge 2 ]] || die "$1 requires a value"
        PASSWORD="$2"
        shift 2
        ;;
      --port)
        [[ $# -ge 2 ]] || die "$1 requires a value"
        PANEL_PORT="$2"
        shift 2
        ;;
      --web-base-path|--base-path)
        [[ $# -ge 2 ]] || die "$1 requires a value"
        WEB_BASE_PATH="$2"
        shift 2
        ;;
      --domain)
        [[ $# -ge 2 ]] || die "$1 requires a value"
        DOMAIN="$2"
        shift 2
        ;;
      --reuse-domain)
        REUSE_DOMAIN=1
        shift
        ;;
      --api-token|--apikey|--api-key)
        [[ $# -ge 2 ]] || die "$1 requires a value"
        API_TOKEN="$2"
        shift 2
        ;;
      --install-url)
        [[ $# -ge 2 ]] || die "$1 requires a value"
        INSTALL_URL="$2"
        shift 2
        ;;
      --cert-search-root)
        [[ $# -ge 2 ]] || die "$1 requires a value"
        CERT_SEARCH_ROOT="$2"
        shift 2
        ;;
      --no-install)
        RUN_INSTALL=0
        shift
        ;;
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "unknown option: $1"
        ;;
    esac
  done
}

validate_args() {
  [[ -n "$USERNAME" ]] || die "--user is required"
  [[ -n "$PASSWORD" ]] || die "--pwd is required"
  [[ -n "$PANEL_PORT" ]] || die "--port is required"
  [[ -n "$WEB_BASE_PATH" ]] || die "--web-base-path is required"
  [[ -n "$DOMAIN" ]] || die "--domain is required"

  [[ "$PANEL_PORT" =~ ^[0-9]+$ ]] || die "port must be numeric"
  (( PANEL_PORT >= 1 && PANEL_PORT <= 65535 )) || die "port must be between 1 and 65535"
  [[ "$WEB_BASE_PATH" == /*/ ]] || die "web base path must start and end with /"
  [[ "$DOMAIN" != *"/"* ]] || die "domain must not include protocol or path"
}

resolve_certificate() {
  local pair
  if [[ "$REUSE_DOMAIN" -eq 1 ]]; then
    if pair="$(find_first_certificate_pair)"; then
      printf '%s' "$pair"
      return 0
    fi
    return 1
  fi

  if pair="$(find_certificate_pair "$DOMAIN")"; then
    printf '%s|%s' "$DOMAIN" "$pair"
    return 0
  fi

  return 1
}

apply_settings() {
  local args=(
    "$XUI_BIN" setting
    -username "$USERNAME"
    -password "$PASSWORD"
    -port "$PANEL_PORT"
    -webBasePath "$WEB_BASE_PATH"
  )

  local pair cert key
  if pair="$(resolve_certificate)"; then
    CERT_DOMAIN="${pair%%|*}"
    pair="${pair#*|}"
    cert="${pair%%|*}"
    key="${pair#*|}"
    DOMAIN="$CERT_DOMAIN"
    log "Reusing certificate for $CERT_DOMAIN"
    args+=(-cert "$cert" -key "$key")
  else
    CERT_DOMAIN="$DOMAIN"
    log "No reusable certificate found for $CERT_DOMAIN; SSL certificate settings will not be changed."
  fi

  if [[ -n "$API_TOKEN" ]]; then
    args+=(-apiToken "$API_TOKEN")
  fi

  run_cmd "${args[@]}"
}

restart_service() {
  run_cmd systemctl restart x-ui
}

main() {
  parse_args "$@"
  validate_args

  if [[ "$RUN_INSTALL" -eq 1 ]]; then
    log "Running upstream 3x-ui installer"
    run_install_script
  else
    log "Skipping upstream 3x-ui installer"
  fi

  apply_settings
  restart_service

  log "Panel URL: https://$DOMAIN:$PANEL_PORT$WEB_BASE_PATH"
}

main "$@"
