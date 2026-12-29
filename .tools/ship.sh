#!/usr/bin/env bash
# ship.sh — biten işi tek komutla main'e taşır:
#   commit -> push -> PR aç -> ready -> merge et -> doğrula
#
# kullanım:  .tools/ship.sh -m "commit başlığı" [-b gövde-dosyası] [--check] [--no-merge]
#
#   -m, --message   commit başlığı (gönderilecek iş varsa zorunlu)
#   -b, --body      PR gövdesi olarak kullanılacak markdown dosyası
#   -F, --commit-file  commit mesajı dosyası (çok satırlı mesaj için)
#       --check     göndermeden önce dört test koşumunu çalıştır, biri kırılırsa dur
#       --no-merge  PR'ı aç, merge etme (incelemeye bırakacaksan)
#
# PR'lar REST ile açılıyor: `gh pr edit`/`gh pr create` bu repoda "Projects (classic)"
# GraphQL alanını okumaya çalışıp hata veriyor, `gh api` vermiyor.

set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

branch="$(git branch --show-current)"
case "$branch" in
  arena/*) ;;
  *) echo "! beklenen arena/* branch'i, bulunan: $branch" >&2; exit 1 ;;
esac

title=""
body=""
commit_file=""
run_check=0
do_merge=1
while [ $# -gt 0 ]; do
  case "$1" in
    -m | --message)
      title="${2:-}"
      shift 2
      ;;
    -b | --body)
      body="${2:-}"
      shift 2
      ;;
    -F | --commit-file)
      commit_file="${2:-}"
      shift 2
      ;;
    --check)
      run_check=1
      shift
      ;;
    --no-merge)
      do_merge=0
      shift
      ;;
    *)
      echo "! bilinmeyen seçenek: $1" >&2
      exit 1
      ;;
  esac
done

if [ "$run_check" = "1" ]; then
  echo "· build + parse-all + boot + driver + integrate + smoke"
  python3 menu-port/build.py >/dev/null
  node .tools/parse-all.mjs | tail -1
  node .tools/compose.mjs --boot | tail -1
  node .tools/compose.mjs | tail -2 | head -1
  node .tools/compose.mjs --integrate | tail -2 | head -1
  (cd menu-port && "${LUA_PY:-/tmp/luav/bin/python3}" ../.tools/runsmoke.py | tail -1)
fi

# 1) commit
if [ -n "$(git status --porcelain)" ]; then
  if [ -z "$title" ]; then
    echo "! gönderilecek iş var ama commit başlığı yok (-m)" >&2
    exit 1
  fi
  git add -A
  if [ -n "$commit_file" ] && [ -f "$commit_file" ]; then
    git commit -F "$commit_file" --quiet
  else
    git commit -m "$title" --quiet
  fi
  echo "· commit: $(git log --oneline -1 | cut -c1-72)"
elif [ -z "$(git log "origin/$branch.." --oneline 2>/dev/null)" ] &&
  ! git log "origin/main.." --oneline | grep -q .; then
  echo "= gönderilecek bir şey yok (ağaç temiz, branch main'in gerisinde değil)"
  exit 0
fi

# 2) push
git push "origin" "$branch" >/dev/null
echo "· push: $branch"

# 3) PR
pr="$(gh pr list --state open --head "$branch" --json number --jq '.[0].number // empty')"
if [ -z "$pr" ]; then
  # "https://github.com/o/r.git" ve "git@github.com:o/r.git" -> "o/r"
  slug="$(git remote get-url origin | sed -E 's#\.git$##; s#^(https?://[^/]+/|ssh://[^/]+/|git@[^:]+:)##')"
  args=(-X POST "repos/$slug/pulls"
    -f head="$branch" -f base=main -f "title=$title" --jq .number)
  if [ -n "$body" ] && [ -f "$body" ]; then args+=(-F "body=@$body"); fi
  pr="$(gh api "${args[@]}")"
  echo "· PR #$pr açıldı"
else
  echo "· açık PR zaten var: #$pr"
fi
gh pr ready "$pr" >/dev/null 2>&1 || true

# 4) merge edilebilir olsun
for _ in 1 2 3 4 5 6 7 8 9 10; do
  state="$(gh pr view "$pr" --json mergeable,mergeStateStatus \
    --jq '.mergeable + "/" + .mergeStateStatus' 2>/dev/null || echo UNKNOWN/UNKNOWN)"
  [ "$state" = "MERGEABLE/CLEAN" ] && break
  case "$state" in
    CONFLICTING* | DIRTY*) echo "! PR temiz merge edilemiyor: $state" >&2; exit 1 ;;
  esac
  sleep 3
done
if [ "$state" != "MERGEABLE/CLEAN" ]; then
  echo "! GitHub hâlâ hesaplıyor: $state" >&2
  exit 1
fi

if [ "$do_merge" = "0" ]; then
  echo "= merge edilmedi (istek üzerine), PR #$pr hazır"
  exit 0
fi

# 5) merge + doğrulama
gh pr merge "$pr" --merge
sleep 2
final="$(gh pr view "$pr" --json state --jq .state)"
url="$(gh pr view "$pr" --json url --jq .url)"
echo "· PR #$pr -> $final  $url"
[ "$final" = "MERGED" ]
