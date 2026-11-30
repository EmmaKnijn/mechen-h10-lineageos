#!/usr/bin/env bash
set -euo pipefail

REMOTE_HOST="${REMOTE_HOST:-root@192.168.106.9}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "=== [1/4] Provisioning persistent storage (/dev/sda1 -> /mnt/lineage-src) and RAM tmpfs (/mnt/lineage-out) on ${REMOTE_HOST} ==="
ssh -o BatchMode=yes "${REMOTE_HOST}" bash -s <<'REMOTE_EOF'
set -euo pipefail

# 1. Create VG/LV on unused 465 GiB /dev/sda1 if not already present
if ! vgs vg-build >/dev/null 2>&1; then
    echo "Creating VG vg-build on /dev/sda1..."
    vgcreate vg-build /dev/sda1
fi

if ! lvs vg-build/lineage-src >/dev/null 2>&1; then
    echo "Creating LV lineage-src (100%FREE) on vg-build..."
    lvcreate -l 100%FREE -n lineage-src vg-build
    mkfs.ext4 -L lineage-src /dev/vg-build/lineage-src
fi

mkdir -p /mnt/lineage-src /mnt/lineage-out
if ! mountpoint -q /mnt/lineage-src; then
    mount -o noatime /dev/vg-build/lineage-src /mnt/lineage-src
fi

# Persist /mnt/lineage-src in /etc/fstab if missing
if ! grep -q '/mnt/lineage-src' /etc/fstab; then
    echo '/dev/vg-build/lineage-src /mnt/lineage-src ext4 defaults,noatime 0 2' >> /etc/fstab
fi

# Mount 180 GiB RAM tmpfs for build out/
if ! mountpoint -q /mnt/lineage-out; then
    mount -t tmpfs -o size=180G,mode=0777 tmpfs /mnt/lineage-out
else
    mount -o remount,size=180G /mnt/lineage-out
fi

mkdir -p /mnt/lineage-src/docker /mnt/lineage-src/lineage-20 /mnt/lineage-src/lineage-21 /mnt/lineage-src/lineage-22 /mnt/lineage-src/ccache /mnt/lineage-src/m404-config /mnt/lineage-src/out-dist
chown -R 1000:1000 /mnt/lineage-src/lineage-20 /mnt/lineage-src/lineage-21 /mnt/lineage-src/lineage-22 /mnt/lineage-src/ccache /mnt/lineage-src/out-dist /mnt/lineage-out

echo "=== [2/4] Installing and starting Docker on ${HOSTNAME} ==="
# Point Docker data-root onto /mnt/lineage-src/docker so 16G pve-root stays clean
mkdir -p /etc/docker
cat > /etc/docker/daemon.json <<'JSON'
{
  "data-root": "/mnt/lineage-src/docker"
}
JSON

if ! command -v docker >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y --no-install-recommends docker.io docker-cli rsync
fi

systemctl enable --now docker
docker info --format 'Docker {{.ServerVersion}} | DataRoot={{.DockerRootDir}} | Storage={{.Driver}}'
df -h / /mnt/lineage-src /mnt/lineage-out
REMOTE_EOF

echo "=== [3/4] Syncing Dockerfile, scripts, and MECHEN H10 overlay to ${REMOTE_HOST}:/mnt/lineage-src/m404-config/ ==="
rsync -avz --delete \
    "${REPO_ROOT}/scripts/Dockerfile" \
    "${REPO_ROOT}/scripts/remote_build_lineage20.sh" \
    "${REPO_ROOT}/scripts/remote_build_lineage21.sh" \
    "${REPO_ROOT}/scripts/remote_build_lineage22.sh" \
    "${REPO_ROOT}/overlay" \
    "${REMOTE_HOST}:/mnt/lineage-src/m404-config/"

echo "=== [4/4] Fetching repo tool and building lineage20-builder:ubuntu22.04 Docker image on ${REMOTE_HOST} ==="
ssh -o BatchMode=yes "${REMOTE_HOST}" bash -s <<'REMOTE_BUILD_EOF'
set -euo pipefail
curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o /mnt/lineage-src/m404-config/repo
chmod a+x /mnt/lineage-src/m404-config/repo
docker build -t lineage20-builder:ubuntu22.04 -f /mnt/lineage-src/m404-config/Dockerfile /mnt/lineage-src/m404-config
docker run --rm \
    --security-opt apparmor=unconfined \
    --security-opt seccomp=unconfined \
    --ulimit nofile=65536:65536 \
    lineage20-builder:ubuntu22.04 \
    bash -c 'git --version && git lfs version && python3 --version && java -version 2>&1 | head -n 1 && which repo secilc ccache'
REMOTE_BUILD_EOF

echo "Remote Docker build environment ready!"
