#!/usr/bin/env bash
# Run from the checkout. Never enable xtrace while reading IAM or Lockbox data.
set +x
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
root=$PWD
mode=${1:-help}
case "$mode" in
  plan-bootstrap|bootstrap|publish|plan|apply|check|destroy) ;;
  *) echo "Use: bash scripts/deploy.sh plan-bootstrap|bootstrap|publish|plan|apply|check|destroy" >&2; exit 2 ;;
esac
tf() { terraform -chdir="$root/terraform" "$@"; }
die() { echo "$*" >&2; exit 1; }

python3 scripts/package_function.py
tf init -input=false -lockfile=readonly
tf validate
release="$root/terraform/.taskflow-release"
if [[ $mode == check ]]; then
  url=$(tf output -raw application_url)
  for attempt in {1..60}; do
    if curl --max-time 6 -fsS "$url/health" | python3 -c 'import json,sys; sys.exit(json.load(sys.stdin)["status"] != "ok")' 2>/dev/null; then
      echo "Ready: $url"
      curl -fsS --max-time 10 "$url/api/version"
      curl -fsS --max-time 10 "$url/api/tasks?per_page=1"
      exit 0
    fi
    sleep 5
  done
  die "ALB readiness check timed out"
fi

: "${YC_TOKEN:?Export YC_TOKEN from yc iam create-token}"
: "${TF_VAR_cloud_id:?Set the target cloud ID}"
: "${TF_VAR_folder_id:?Set the target folder ID}"
target=(-var="cloud_id=$TF_VAR_cloud_id" -var="folder_id=$TF_VAR_folder_id")
state=$(tf state list 2>&1) || {
  [[ $state == *"No state file was found"* ]] || die "$state"
  state=""
}
if [[ $mode == bootstrap || $mode == plan-bootstrap ]]; then
  [[ ! -e $release && $state != *'yandex_compute_instance_group.app'* && $state != *'yandex_mdb_postgresql_cluster.db'* && $state != *'yandex_message_queue.'* ]] ||
    die "Existing deployment detected. Use plan or apply."
  action=apply
  [[ $mode != plan-bootstrap ]] || action=plan
  tf "$action" "${target[@]}" -var=image_digest=bootstrap
  exit 0
fi

repo=$(tf output -raw image_repository)
if [[ $mode == publish ]]; then
  # Preserve Docker Desktop's engine when isolating registry credentials.
  if [[ -z ${DOCKER_HOST:-} ]]; then
    DOCKER_HOST=$(docker context inspect --format '{{.Endpoints.docker.Host}}')
    export DOCKER_HOST
  fi
  unset DOCKER_CONTEXT
  temp=$(mktemp -d)
  trap 'rm -f "$temp/config.json" "$temp/build.json"; rm -rf "$temp/buildx"; rmdir "$temp" 2>/dev/null || true' EXIT
  export DOCKER_CONFIG="$temp"
  printf '%s' "$YC_TOKEN" | docker login --username iam --password-stdin registry.yandexcloud.net
  docker buildx build --platform linux/amd64 --target backend --push \
    --provenance=false --metadata-file "$temp/build.json" -t "$repo:build-$(date -u +%Y%m%d%H%M%S)" .
  digest=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["containerimage.digest"])' "$temp/build.json")
  [[ $digest =~ ^sha256:[a-f0-9]{64}$ ]] || die "Unexpected digest"
  docker buildx imagetools inspect "$repo@$digest" >/dev/null
  printf '%s@%s\n' "$repo" "$digest" > "$release.tmp"
  mv "$release.tmp" "$release"
  cat "$release"
  exit 0
fi

if [[ $mode == destroy && ! -f $release && $state != *'yandex_mdb_postgresql_cluster.db'* ]]; then
  tf destroy "${target[@]}" -var=image_digest=bootstrap
  exit 0
fi
[[ -f $release ]] || die "Run publish first or restore the deployment's .taskflow-release file."
ref=$(cat "$release")
digest=${ref##*@}
[[ $digest =~ ^sha256:[a-f0-9]{64}$ && $ref == "$repo@$digest" ]] || die "Image does not match registry"
: "${YC_MESSAGE_QUEUE_ACCESS_KEY:?Set the deployment account YMQ key ID}"
: "${YC_MESSAGE_QUEUE_SECRET_KEY:?Set the deployment account YMQ secret}"
secret=$(tf output -json secret_ids | python3 -c 'import json,sys;print(json.load(sys.stdin)["database"])')
TF_VAR_db_password=$(yc lockbox payload get --id "$secret" --key password)
export TF_VAR_db_password
[[ -n $TF_VAR_db_password ]] || die "Lockbox did not return a password"
tf "$mode" "${target[@]}" -var="image_digest=$digest"
if [[ $mode == destroy ]]; then
  rm -f "$release"
fi
