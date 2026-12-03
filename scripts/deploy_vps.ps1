[CmdletBinding()]
param([switch]$PrepareOnly)

$ErrorActionPreference = 'Stop'
$sshTarget = 'ubuntu@v1.stephen.bid'
$site = 'https://tutor.stephen.bid'
$sshOptions = @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=12')
$repo = Split-Path -Parent $PSScriptRoot
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('aitutor-deploy-' + [guid]::NewGuid().ToString('N'))

function Invoke-Native {
    param([string]$Program, [Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Program exited with code $LASTEXITCODE."
    }
}

function Assert-CleanSources {
    $changes = Invoke-Native git status --porcelain --untracked-files=normal -- app backend
    if ($changes) {
        throw "Commit your app and backend changes before deploying so both builds use the same source revision."
    }
}

# The shell script runs on the VPS. Its inputs are the uploaded files and the
# existing production installation. The client never reads server credentials.
$remoteScript = @'
#!/usr/bin/env bash
set -euo pipefail
umask 077

stage=$1
commit=$2
web_hash=$3
prepare_only=$4
root=/home/ubuntu/docker/aitutor
backend=$root/backend
web=$root/app/build/web
project=aitutor
suffix=${stage##*.}
image=learning-companion-backend:deploy-$suffix
rollback_image=learning-companion-backend:rollback-$suffix
backup=$stage/previous
compose() { docker compose -p "$project" --project-directory "$backend" "$@"; }

exec 9>"$HOME/.aitutor-deploy.lock"
flock -n 9 || { echo 'Another AI Tutor deployment is running.' >&2; exit 1; }
test -f "$backend/.env"
test -f "$web/main.dart.js"
tar -xpzf "$stage/backend.tar.gz" -C "$stage"
tar -xpzf "$stage/web.tar.gz" -C "$stage"
printf '%s  %s\n' "$web_hash" "$stage/web/main.dart.js" | sha256sum --check

firebase=$backend/secrets/firebase-admin.json
python3 - "$stage/web/assets/assets/firebase.json" "$firebase" <<'PY'
import json
import sys
from pathlib import Path

public, admin = (json.loads(Path(path).read_text(encoding="utf-8-sig")) for path in sys.argv[1:])
if not public.get("projectId") or public["projectId"] != admin.get("project_id"):
    raise SystemExit("The web build and server credential use different Firebase projects.")
PY

ocr=$(docker compose --env-file "$backend/.env" -f "$stage/backend/compose.yaml" config --format json |
    python3 -c 'import json,sys; print(json.load(sys.stdin)["services"]["api"]["build"]["args"]["ENABLE_OCR"])')
docker build --tag "$image" --build-arg "ENABLE_OCR=$ocr" "$stage/backend"
docker run --rm --network none -v "$firebase:/run/secrets/firebase-admin.json:ro" \
    "$image" test -r /run/secrets/firebase-admin.json

pg=$(compose ps -q postgres)
api=$(compose ps -q api)
test -n "$pg"
test -n "$api"
query() {
    docker exec "$pg" psql -XAtq -v ON_ERROR_STOP=1 -U learning_companion -d learning_companion -c "$1"
}
database_revision() { query 'select version_num from alembic_version'; }
snapshot() {
    docker exec "$pg" pg_dump --format=custom --no-owner --no-acl \
        -U learning_companion -d learning_companion > "$1"
    test -s "$1"
}

before=$(database_revision)
head=$(docker run --rm --network none "$image" alembic heads | awk '{print $1}')
test -n "$before"
[[ "$head" =~ ^[[:alnum:]_]+$ ]]
counts="select 'households', count(*) from households union all select 'children', count(*) from children union all select 'activities', count(*) from household_tasks union all select 'answers', count(*) from learning_attempts order by 1"

if [[ "$before" != "$head" ]]; then
    snapshot "$stage/rehearsal.dump"
    (
        rehearsal=aitutor-rehearsal-$suffix
        trap 'docker stop "$rehearsal" >/dev/null 2>&1 || true; docker network rm "$rehearsal" >/dev/null 2>&1 || true' EXIT
        docker network create --internal "$rehearsal" >/dev/null
        postgres_image=$(docker inspect --format '{{.Image}}' "$pg")
        docker run --rm -d --network "$rehearsal" --name "$rehearsal" \
            -e POSTGRES_DB=learning_companion -e POSTGRES_USER=learning_companion \
            -e POSTGRES_PASSWORD=synthetic-rehearsal "$postgres_image" >/dev/null
        for attempt in {1..40}; do
            if docker exec "$rehearsal" pg_isready -h 127.0.0.1 >/dev/null; then break; fi
            sleep 1
        done
        rehearsal_query() {
            docker exec "$rehearsal" psql -XAtq -v ON_ERROR_STOP=1 \
                -U learning_companion -d learning_companion -c "$1"
        }
        docker exec -i "$rehearsal" pg_restore --exit-on-error --single-transaction \
            --no-owner --no-acl -U learning_companion -d learning_companion < "$stage/rehearsal.dump"
        original_counts=$(rehearsal_query "$counts")
        docker run --rm --network "$rehearsal" -e DB_HOST="$rehearsal" \
            -e DB_NAME=learning_companion -e DB_USER=learning_companion \
            -e DB_PASSWORD=synthetic-rehearsal "$image" alembic upgrade head
        test "$(rehearsal_query 'select version_num from alembic_version')" = "$head"
        test "$(rehearsal_query "$counts")" = "$original_counts"
    )
    rm -- "$stage/rehearsal.dump"
    echo "Verified database upgrade from $before to $head on a copy."
fi

if [[ "$prepare_only" == 1 ]]; then
    echo "Prepared $commit. Live services are still running."
    exit 0
fi

if [[ "$(query "select count(*) from exercise_draft_jobs where state = 'running'")" != 0 ]]; then
    echo 'An exercise draft is running. Let it finish before deploying.' >&2
    exit 1
fi

sync_backend() {
    rsync -a --delete --exclude='/.env' --exclude='/secrets/' "$1/" "$2/"
}
mkdir -m 700 "$backup" "$backup/backend"
sync_backend "$backend" "$backup/backend"
docker tag "$(docker inspect --format '{{.Image}}' "$api")" "$rollback_image"

rollback_if_needed() {
    local code=$?
    if (( code != 0 )); then
        set +e
        local current
        current=$(database_revision)
        if [[ "$current" == "$before" ]]; then
            echo 'Restoring the previous app and backend image.' >&2
            sync_backend "$backup/backend" "$backend"
            if [[ -d "$backup/web" ]]; then
                if [[ -d "$web" ]]; then mv "$web" "$stage/failed-web"; fi
                mv "$backup/web" "$web"
            fi
            docker tag "$rollback_image" learning-companion-backend:local
            compose up -d --no-build --wait --wait-timeout 150 api worker
        else
            echo "The database revision changed. The backup is at $backup/database.dump." >&2
        fi
    fi
    return "$code"
}
trap rollback_if_needed EXIT
compose stop api worker
snapshot "$backup/database.dump"
docker exec -i "$pg" pg_restore --list < "$backup/database.dump" > /dev/null
sync_backend "$stage/backend" "$backend"
mv "$web" "$backup/web"
mv "$stage/web" "$web"
docker tag "$image" learning-companion-backend:local
compose up -d --no-build --wait --wait-timeout 150 api worker
test "$(database_revision)" = "$head"
compose exec -T api python -c 'import hashlib, sys, urllib.request
with urllib.request.urlopen("http://127.0.0.1:8000/main.dart.js", timeout=10) as response:
    if hashlib.sha256(response.read()).hexdigest() != sys.argv[1]:
        raise SystemExit("The API is serving a different web bundle.")
' "$web_hash" </dev/null
printf '%s\n' "$commit" > "$root/DEPLOYED_COMMIT"
trap - EXIT
echo "Deployed $commit at database revision $head. Backup: $backup"
'@

Push-Location $repo
try {
    Assert-CleanSources
    $commit = (Invoke-Native git rev-parse --short=12 HEAD).Trim()
    if (Invoke-Native git ls-tree --name-only -r $commit -- backend/.env backend/secrets) {
        throw 'The selected commit contains private backend configuration.'
    }
    if (-not (Test-Path 'app/assets/firebase.json' -PathType Leaf)) {
        throw 'Set up the public app/assets/firebase.json before deploying.'
    }

    Push-Location app
    try {
        Invoke-Native flutter pub get --enforce-lockfile
        Invoke-Native dart run build_runner build
        Invoke-Native flutter build web --no-pub
    } finally {
        Pop-Location
    }
    Assert-CleanSources
    if ((Invoke-Native git rev-parse --short=12 HEAD).Trim() -ne $commit) {
        throw 'HEAD changed during the web build. Run the deployment again.'
    }
    $webHash = (Get-FileHash 'app/build/web/main.dart.js' -Algorithm SHA256).Hash.ToLowerInvariant()
    New-Item -ItemType Directory -Path $scratch | Out-Null
    $backendArchive = Join-Path $scratch 'backend.tar.gz'
    $webArchive = Join-Path $scratch 'web.tar.gz'
    $shellFile = Join-Path $scratch 'deploy.sh'
    Invoke-Native git archive --format=tar.gz --output $backendArchive $commit backend
    Invoke-Native tar -czf $webArchive -C app/build web
    [IO.File]::WriteAllText($shellFile, $remoteScript.Replace("`r", ''))

    $stage = (Invoke-Native ssh @sshOptions $sshTarget 'umask 077; mktemp -d /home/ubuntu/.aitutor-deploy.XXXXXX').Trim()
    if ($stage -cnotmatch '^/home/ubuntu/\.aitutor-deploy\.[A-Za-z0-9]{6}$') {
        throw 'The server did not return the expected staging directory.'
    }
    Write-Host "Staging $commit on the VPS at $stage"
    Invoke-Native scp @sshOptions $backendArchive $webArchive $shellFile "${sshTarget}:$stage/"
    Invoke-Native ssh @sshOptions $sshTarget "bash $stage/deploy.sh $stage $commit $webHash $([int]$PrepareOnly.IsPresent)"

    if (-not $PrepareOnly) {
        Invoke-Native curl.exe -fsS --retry 3 --max-time 20 "$site/api/v1/health/ready"
        $servedBundle = Join-Path $scratch 'served.js'
        Invoke-Native curl.exe -fsS --retry 3 --max-time 30 --output $servedBundle "$site/main.dart.js"
        if ((Get-FileHash $servedBundle -Algorithm SHA256).Hash.ToLowerInvariant() -ne $webHash) {
            throw "The VPS is updated, but $site still serves a different web bundle. Check the proxy cache."
        }
        Write-Host "`nVerified $commit at $site"
    }
} finally {
    Pop-Location
    foreach ($name in @('backend.tar.gz', 'web.tar.gz', 'deploy.sh', 'served.js')) {
        $path = Join-Path $scratch $name
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            Remove-Item -LiteralPath $path -Force
        }
    }
    if (Test-Path -LiteralPath $scratch -PathType Container) {
        Remove-Item -LiteralPath $scratch
    }
}
