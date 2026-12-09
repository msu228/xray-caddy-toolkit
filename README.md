[English](README.md) | [Русский](README_RU.md)

# Xray / Caddy Toolkit

Configuration examples and Linux maintenance tools derived from a running 3x-ui infrastructure. Adapt before deployment; these are not a turnkey installation.

## Templates

| Xray inbound fragment | Caddy example | Transport |
|---|---|---|
| CDN-GET.json | yandex-cdn.Caddyfile, vk-cdn.Caddyfile | XHTTP, GET uplink |
| CDN-POST.json | turboflare-cdn.Caddyfile | XHTTP, POST uplink |
| direct-xray-behind-caddy.json | direct.Caddyfile | XHTTP, TLS at Caddy |
| grpc-reality.json | None | gRPC / REALITY |

JSON files are panel-derived inbound fragments, not complete Xray configurations. Configure clients, generate keys in the panel, replace example domains and addresses, and match client transport settings. Some fields require compatible recent Xray/UwURay builds. CDN capabilities and origin TLS policies must be checked with the provider. Internal Caddy certificates require explicit trust at the origin client. The REALITY example requires a suitable target and locally assigned listen address; it cannot share the same IP and port with Caddy.

The Caddy examples overwrite X-Real-IP and X-Forwarded-For with the immediate peer address. Behind a CDN this is normally the CDN address, not the end user. Do not trust arbitrary client-supplied forwarding headers. Keep XHTTP listeners on loopback and validate the origin access policy.

## UwURay updater

Linux x86-64, systemd, 3x-ui default binary path. Requires Bash, curl, Python 3, util-linux, procps and GNU coreutils. Checks GitHub release metadata, asset size and SHA-256, locks concurrent runs, replaces the binary and attempts rollback if the process health check fails. The digest is not an independent signature; process checks do not prove client connectivity.

```sh
sudo install -m 0700 files/scripts/update-uwuray.sh /usr/local/bin/
sudo /usr/local/bin/update-uwuray.sh --check
sudo /usr/local/bin/update-uwuray.sh --apply
```

For multiple nodes, copy `inventory/hosts.example.yml` to `inventory/hosts.yml`, edit hosts, and run:

```sh
ansible-playbook -i inventory/hosts.yml playbooks/deploy-uwuray.yml
```

Requires Ansible and a running cron daemon on each target. Installs the updater and schedules root cron at 05:15 server time by default. Override `uwuray_update_hour` and `uwuray_update_minute` per host. Updates restart x-ui; test on one node first. Automatic updates may introduce incompatible releases.

## Custom Caddy updater

For Debian/Ubuntu with systemd, Go, xcaddy, git, curl, Python 3, dpkg and libcap tools. Assumes `/usr/bin/caddy` points to `/usr/bin/caddy.custom`. Builds Caddy with pinned Naive forward proxy and rate-limit modules, validates configuration and checks the local HTTPS endpoint. Install the example environment as root-owned `/etc/caddy/build.env` (mode 0600), set HEALTH_HOST to a valid local HTTPS site, and review pinned versions. This file is sourced as shell code; never use an untrusted file.

```sh
sudo install -m 0700 files/scripts/update-caddy.sh /usr/local/bin/
sudo /usr/local/bin/update-caddy.sh --check
sudo /usr/local/bin/update-caddy.sh --apply
sudo /usr/local/bin/update-caddy.sh --rollback
```

## Validation and license

Public examples were sanitized and JSON/YAML parsing and Bash syntax checked. The public variants have not been deployed or tested end-to-end. Validate with your installed Xray and Caddy versions before use. AI-assisted preparation of public examples. Original toolkit files: GPL-3.0-only; external software retains its own licenses.
