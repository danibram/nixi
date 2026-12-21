set -euo pipefail
umask 077
cd /var/lib/konae-drill-tools
sha256sum --check --status <<'CHECKSUMS'
7c5bd8512c6e966455b1d198209358b2d191c77a83ab377c4073281065fb855f  minio
01f866e9c5f9b87c2b09116fa5d7c06695b106242d829a8bb32990c00312e891  mc
ddc7587a55ad52ee473d62b3a2a7f539b082c1cd43b098c55b23f9d96dae15de  verify-konae
CHECKSUMS
test "$(df -PB1 /var/tmp | awk 'END {print $4}')" -gt 8589934592
dir=$(mktemp -d /var/tmp/konae-restore.XXXXXXXX)
trap 'rm -rf -- "$dir"' EXIT
id=$(curl --max-time 10 -fsS http://127.0.0.1:8787/_konae/health |
  jq -re '.copies.targets[]|select(.kind=="directory")|.lastCopyId')
mkdir "$dir/data"
chown 10001:10001 "$dir/data"
image=$(/run/current-system/sw/bin/podman inspect konae --format '{{.Image}}')
test -n "$KONAE_COPY_SECRET"
test -n "$KONAE_STORAGE_SECRET"
cat >"$dir/restore" <<'SUB'
set -eu
export HOME=/tmp
export MINIO_ROOT_USER=$(cat /proc/sys/kernel/random/uuid)
export MINIO_ROOT_PASSWORD=$(cat /proc/sys/kernel/random/uuid)
export MINIO_BROWSER=off MINIO_UPDATE=off
export KONAE_STORAGE_S3_ACCESS_KEY=$MINIO_ROOT_USER KONAE_STORAGE_S3_SECRET_KEY=$MINIO_ROOT_PASSWORD KONAE_STORAGE_S3_ENDPOINT=http://127.0.0.1:9900 KONAE_STORAGE_S3_BUCKET=konae-restore-drill
export MC_HOST_lab="http://$MINIO_ROOT_USER:$MINIO_ROOT_PASSWORD@127.0.0.1:9900"
mkdir /data/destination /data/objects
/tools/minio server --address 127.0.0.1:9900 /data/objects >/tmp/minio-log 2>&1 &
trap 'kill $!' EXIT
curl -fs --retry 10 --retry-connrefused --retry-delay 1 -o /dev/null http://127.0.0.1:9900/minio/health/ready
/tools/mc mb lab/konae-restore-drill
export TMPDIR=/data/destination
/tools/verify-konae restore --verify-only --from /copies --copy "$1"
SUB
chmod 644 "$dir/restore"
/run/current-system/sw/bin/podman run --name konae-verify-copy --rm --pull=never --network=none --cpus=1 --memory=1450m \
  --user 10001:10001 --security-opt=no-new-privileges --timeout=1200 \
  -v "$dir/data:/data" -v "$dir/restore:/restore:ro" -v /var/lib/konae-drill-tools/minio:/tools/minio:ro -v /var/lib/konae-drill-tools/mc:/tools/mc:ro \
  -v /var/lib/konae-drill-tools/verify-konae:/tools/verify-konae:ro \
  -v /var/lib/konae-copies:/copies:ro -e KONAE_DATA_DIR=/data/destination \
  -e KONAE_COPY_SECRET -e KONAE_STORAGE_SECRET --entrypoint /bin/sh "$image" /restore "$id" \
  >"$dir/out" 2>&1
tail -1 "$dir/out" | jq -e --arg point "$id" 'select(.verified==true and .installationPoint==$point)
  | {verified,installationPoint,deployments,files,elapsedMs}' >"$dir/result"
install -m 600 "$dir/result" "$STATE_DIRECTORY/last.json.tmp"
mv "$STATE_DIRECTORY/last.json.tmp" "$STATE_DIRECTORY/last.json"
cat "$STATE_DIRECTORY/last.json"
