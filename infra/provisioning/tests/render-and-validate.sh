#!/usr/bin/env bash
set -euo pipefail

# Local validation for obs-stack provisioning (no cloud creds, no paid resources).
# - terraform fmt -check
# - renders cloud-init templates via templatefile() (terraform console)
# - structural security assertions on rendered cloud-init
# - terraform init -backend=false && terraform validate per provider/example
# - local Docker swarm init/join smoke test (proves swarm mechanics)

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
PROV="$ROOT/infra/provisioning"
TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "==> [1/5] terraform fmt -check"
terraform fmt -check -recursive "$PROV"

echo "==> [2/5] render cloud-init templates (terraform console)"
mkdir -p "$TMP/render"
printf 'terraform { required_version = ">= 1.5.0" }\n' > "$TMP/render/main.tf"
terraform -chdir="$TMP/render" init -input=false >/dev/null
MANAGER_YAML="$TMP/manager.yaml"
WORKER_YAML="$TMP/worker.yaml"

# Render manager template (use absolute path via env var to keep quoting sane)
export TF_TEMPLATE_PATH="$PROV"
printf 'templatefile("%s/cloud-init/manager.yaml.tftpl", { hostname = "obs-mgr-1", ssh_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKey user@example", admin_cidr = "203.0.113.10/32", vpc_cidr = "10.0.0.0/16", advertise_ip = "", secret_path = "obs-stack/dev", secret_put_script = "      obs_secret_put() { local n=\\"$1\\" v=\\"$2\\"; mkdir -p /tmp/obs-secrets; printf \\"%%s\\" \\"$v\\" > \\"/tmp/obs-secrets/$(echo $n | tr / _)\\"; }" })\n' "$PROV" | terraform -chdir="$TMP/render" console > "$MANAGER_YAML"
python3 -c "import sys,json; p=sys.argv[1]; s=open(p).read().strip(); s=json.loads(s) if s.startswith(chr(34)) else s; open(p,'w').write(s+(chr(10) if not s.endswith(chr(10)) else ''))" "$MANAGER_YAML"

# Render worker template
printf 'templatefile("%s/cloud-init/worker.yaml.tftpl", { hostname = "obs-wkr-1", ssh_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKey user@example", admin_cidr = "203.0.113.10/32", vpc_cidr = "10.0.0.0/16", manager_ip = "10.0.0.10", secret_path = "obs-stack/dev", secret_get_script = "      obs_secret_get() { local n=\\"$1\\"; cat \\"/tmp/obs-secrets/$(echo $n | tr / _)\\"; }" })\n' "$PROV" | terraform -chdir="$TMP/render" console > "$WORKER_YAML"
python3 -c "import sys,json; p=sys.argv[1]; s=open(p).read().strip(); s=json.loads(s) if s.startswith(chr(34)) else s; open(p,'w').write(s+(chr(10) if not s.endswith(chr(10)) else ''))" "$WORKER_YAML"

echo "    rendered: manager=$(wc -l < "$MANAGER_YAML") lines, worker=$(wc -l < "$WORKER_YAML") lines"

echo "==> [3/5] cloud-init structural assertions"
python3 - "$MANAGER_YAML" "$WORKER_YAML" <<'PY2'
import sys
mgr = open(sys.argv[1]).read()
wkr = open(sys.argv[2]).read()

def assert_in(label, needle, haystack):
    assert needle in haystack, f"{label}: missing {needle!r}"
def assert_not_in(label, needle, haystack):
    assert needle not in haystack, f"{label}: must not contain {needle!r}"

for name, y in [('manager', mgr), ('worker', wkr)]:
    assert_in(name, "PasswordAuthentication no", y)
    assert_in(name, "PermitRootLogin no", y)
    assert_in(name, "ufw default deny incoming", y)
    assert_in(name, "ufw allow from 203.0.113.10/32 to any port 22 proto tcp", y)
    assert_in(name, "2377", y)
    assert_in(name, "7946", y)
    assert_in(name, "4789", y)
    assert_in(name, "curl -fsSL https://get.docker.com | sh", y)
    assert_not_in(name, "SWMTKN", y)
    assert_not_in(name, "PASSWORD=", y)

assert_in('manager', "docker swarm init", mgr)
assert_in('manager', "worker-join-token", mgr)
assert_in('manager', "obs-secret-put", mgr)
assert_in('manager', "ufw allow 80/tcp", mgr)
assert_in('manager', "ufw allow 443/tcp", mgr)

assert_in('worker', "docker swarm join --token", wkr)
assert_in('worker', "10.0.0.10:2377", wkr)
assert_in('worker', "obs-secret-get", wkr)
assert_not_in('worker', "ufw allow 80/tcp", wkr)
assert_not_in('worker', "ufw allow 443/tcp", wkr)

print('    OK: security + role assertions passed')
PY2

echo "==> [4/5] terraform validate (providers + modules + examples)"
for p in aws azure digitalocean gcp hetzner; do
  echo "    - providers/$p"
  terraform -chdir="$PROV/providers/$p" init -backend=false -input=false >/dev/null
  terraform -chdir="$PROV/providers/$p" validate >/dev/null
done

echo "    - modules/cloudinit"
terraform -chdir="$PROV/modules/cloudinit" init -backend=false -input=false >/dev/null
terraform -chdir="$PROV/modules/cloudinit" validate >/dev/null

for ex in single-node swarm-cluster; do
  echo "    - examples/$ex"
  terraform -chdir="$PROV/examples/$ex" init -backend=false -input=false >/dev/null
  terraform -chdir="$PROV/examples/$ex" validate >/dev/null
done

echo "==> [5/5] local Docker Swarm join smoke test"
if ! command -v docker >/dev/null 2>&1; then
  echo "    SKIP: docker not available"; exit 0
fi
if ! docker info >/dev/null 2>&1; then
  echo "    SKIP: docker daemon not reachable"; exit 0
fi
if docker info 2>/dev/null | grep -q "Swarm: active"; then
  echo "    SKIP: docker already in a swarm (not touching it)"; exit 0
fi

echo "    init swarm..."
docker swarm init --advertise-addr 127.0.0.1 >/dev/null
WORKER_TOKEN="$(docker swarm join-token -q worker)"
MANAGER_TOKEN="$(docker swarm join-token -q manager)"
test -n "$WORKER_TOKEN"
test -n "$MANAGER_TOKEN"
echo "$WORKER_TOKEN" | grep -q '^SWMTKN-'
echo "$MANAGER_TOKEN" | grep -q '^SWMTKN-'
docker node ls >/dev/null
echo "    worker token: ${WORKER_TOKEN:0:12}... (redacted)"
echo "    manager token: ${MANAGER_TOKEN:0:12}... (redacted)"
docker swarm leave --force >/dev/null
echo "    OK: swarm init/token/leave smoke passed"

echo ""
echo "ALL CHECKS PASSED"
