# xui-install-script

A small Bash wrapper for installing 3x-ui and applying repeatable panel settings from command-line arguments.

It can:

- run the official 3x-ui install script;
- set panel username, password, port, and web base path;
- optionally set an API token when supported by the installed 3x-ui binary;
- scan common Let's Encrypt and acme.sh certificate locations and reuse an existing certificate for the given domain, or for a separate `--reuse-domain`;
- run in `--dry-run` mode so you can inspect the commands before changing a server.

The script does not request or renew certificates. It only reuses certificates that already exist on the server.

## Quick Start

Run on a Linux server as root:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/BeanYa/xui-install-script/main/install-3x-ui.sh) \
  --user admin \
  --pwd 'change-this-password' \
  --port 11443 \
  --web-base-path /panel/ \
  --domain panel.example.com
```

Preview without installing or changing settings:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/BeanYa/xui-install-script/main/install-3x-ui.sh) \
  --dry-run \
  --user admin \
  --pwd 'change-this-password' \
  --port 11443 \
  --web-base-path /panel/ \
  --domain panel.example.com
```

Apply settings after 3x-ui is already installed:

```bash
bash install-3x-ui.sh \
  --no-install \
  --user admin \
  --pwd 'change-this-password' \
  --port 11443 \
  --web-base-path /panel/ \
  --domain panel.example.com
```

Set an API token too:

```bash
bash install-3x-ui.sh \
  --user admin \
  --pwd 'change-this-password' \
  --port 11443 \
  --web-base-path /panel/ \
  --domain panel.example.com \
  --api-token 'replace-with-api-token'
```

Reuse a certificate from a different domain while exposing the panel on another domain:

```bash
bash install-3x-ui.sh \
  --user admin \
  --pwd 'change-this-password' \
  --port 11443 \
  --web-base-path /panel/ \
  --domain panel.example.com \
  --reuse-domain cert-source.example.com
```

## Options

| Option | Required | Description |
| --- | --- | --- |
| `--user`, `--username` | Yes | 3x-ui panel username. |
| `--pwd`, `--password` | Yes | 3x-ui panel password. Quote it in your shell. |
| `--port` | Yes | Panel port, from `1` to `65535`. |
| `--web-base-path`, `--base-path` | Yes | Web base path. It must start and end with `/`, for example `/panel/`. |
| `--domain` | Yes | Domain used for the panel access URL. Do not include `https://` or a path. |
| `--reuse-domain` | No | Domain used for certificate discovery. Defaults to `--domain`. Useful when reusing a wildcard or another existing certificate. |
| `--api-token`, `--apikey`, `--api-key` | No | API token passed to `x-ui setting -apiToken ...` when the installed binary supports it. |
| `--install-url` | No | Override the upstream 3x-ui install script URL. |
| `--cert-search-root` | No | Prefix certificate discovery paths. Mostly useful for tests. |
| `--no-install` | No | Skip the upstream installer and only run `x-ui setting`. |
| `--dry-run` | No | Print commands without executing them. |
| `-h`, `--help` | No | Show usage. |

## Certificate Discovery

For `--domain panel.example.com`, the script checks these certificate layouts in order. If `--reuse-domain cert-source.example.com` is provided, it checks the same layouts with `cert-source.example.com` instead.

```text
/etc/letsencrypt/live/panel.example.com/fullchain.pem
/etc/letsencrypt/live/panel.example.com/privkey.pem

/etc/letsencrypt/live/panel.example.com-0001/fullchain.pem
/etc/letsencrypt/live/panel.example.com-0001/privkey.pem

/root/.acme.sh/panel.example.com_ecc/fullchain.cer
/root/.acme.sh/panel.example.com_ecc/panel.example.com.key

/root/.acme.sh/panel.example.com/fullchain.cer
/root/.acme.sh/panel.example.com/panel.example.com.key

$HOME/.acme.sh/panel.example.com_ecc/fullchain.cer
$HOME/.acme.sh/panel.example.com_ecc/panel.example.com.key

$HOME/.acme.sh/panel.example.com/fullchain.cer
$HOME/.acme.sh/panel.example.com/panel.example.com.key
```

When a matching certificate and key pair is found, the script adds:

```bash
-cert /path/to/fullchain -key /path/to/private-key
```

to the `x-ui setting` command. If no pair is found, the script leaves certificate settings unchanged.

## Notes

- Run as root on the target server.
- Use a strong password and quote it to avoid shell expansion.
- Keep `--web-base-path` private and non-obvious.
- Use `--dry-run` first when automating a new server.

## Development

Run the tests:

```bash
bash tests/test.sh
```

Run a syntax check:

```bash
bash -n install-3x-ui.sh
```
