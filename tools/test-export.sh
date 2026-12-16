#!/bin/sh
# Tests tools/export-public.sh in throwaway clones; never touches this repo.
#   sh tools/test-export.sh
set -u
cd "$(dirname "$0")/.." || exit 1
SRC=$(pwd)
DENY="$SRC/private/denylist.txt"
[ -f "$DENY" ] || { echo "test-export: needs private/denylist.txt here"; exit 1; }
SCRATCH=$(mktemp -d)
trap 'rm -rf "$SCRATCH"' EXIT
pass=0; fail=0
ok()  { echo "PASS: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1"; fail=$((fail + 1)); }

# A clean clone of HEAD with the working tree's export script and the denylist.
fresh() {
  d="$SCRATCH/$1"
  git clone -q "$SRC" "$d"
  mkdir -p "$d/tools" "$d/private"
  cp "$SRC/tools/export-public.sh" "$d/tools/export-public.sh"
  [ ! -f "$SRC/tools/check-identifiers.sh" ] || cp "$SRC/tools/check-identifiers.sh" "$d/tools/"
  cp "$DENY" "$d/private/denylist.txt"
  (cd "$d" && git -c core.hooksPath=/dev/null add tools && \
     git -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@example.com commit -q -m script --allow-empty)
  echo "$d"
}
run() { (cd "$1" && sh tools/export-public.sh "$SCRATCH/out-$2") >/dev/null 2>&1; }

d=$(fresh nodeny); rm "$d/private/denylist.txt"
if run "$d" nodeny; then bad "export refuses without denylist"; else ok "export refuses without denylist"; fi

d=$(fresh dirty); echo "change" >> "$d/README.md"
if run "$d" dirty; then bad "export refuses dirty tree"; else ok "export refuses dirty tree"; fi

d=$(fresh homeip); echo "server 192.$((84 * 2)).1.5" > "$d/notes.txt"   # built at runtime: no private IP in this file
(cd "$d" && git -c core.hooksPath=/dev/null add notes.txt && git -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@example.com commit -q -m ip)
if run "$d" homeip; then bad "export refuses home IP"; else ok "export refuses home IP"; fi

# A destination inside the source repo would have its files replaced: refuse, and leave the repo alone.
d=$(fresh inside)
if (cd "$d" && sh tools/export-public.sh "$d/sub") >/dev/null 2>&1 || [ ! -f "$d/README.md" ] || [ ! -f "$d/private/denylist.txt" ]; then
  bad "export refuses destination inside repo"
else
  ok "export refuses destination inside repo"
fi
d=$(fresh itself)
if (cd "$d" && sh tools/export-public.sh "$d") >/dev/null 2>&1 || [ ! -f "$d/README.md" ]; then
  bad "export refuses the repo itself"
else
  ok "export refuses the repo itself"
fi

d=$(fresh clean)
if run "$d" clean && [ -d "$SCRATCH/out-clean/.git" ] && [ ! -e "$SCRATCH/out-clean/private" ] \
   && [ ! -e "$SCRATCH/out-clean/.superpowers" ] && [ -f "$SCRATCH/out-clean/README.md" ]; then
  ok "export copies no private"
else
  bad "export copies no private"
fi

# Lab CI workflows name the home lab's runners: they stay private.
d=$(fresh labci); mkdir -p "$d/.forgejo/workflows"; echo "name: lab" > "$d/.forgejo/workflows/x.yml"
(cd "$d" && git -c core.hooksPath=/dev/null add .forgejo && git -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@example.com commit -q -m lab)
if run "$d" labci && [ ! -e "$SCRATCH/out-labci/.forgejo" ]; then ok "export copies no lab CI"; else bad "export copies no lab CI"; fi

echo "$pass passed, $fail failed"
[ $fail -eq 0 ]
