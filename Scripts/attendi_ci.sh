#!/usr/bin/env bash
# Aspetta una run di GitHub Actions: bash Scripts/attendi_ci.sh <run>
# Esce al primo errore vero o quando tutto e' finito. Se GitHub non trova un Mac rilancia solo i lavori non partiti.
R=giocrosti/spettri-ar
ID=${1:?numero della run}
TRY=0
jobs() { gh api "repos/$R/actions/runs/$ID/jobs" -q '.jobs[] | "\(.name) \(.status) \(.conclusion) \(.id) \(if (.runner_name // "")=="" then "senza-mac" else "con-mac" end)"' 2>/dev/null; }
while :; do
  J=$(jobs)
  if [ -n "$J" ]; then
    echo "$J" | grep -q " failure .* con-mac" && break
    if ! echo "$J" | grep -qE " (queued|in_progress|waiting|pending) "; then
      if echo "$J" | grep -qE " (cancelled|failure) .* senza-mac" && [ "$TRY" -lt 15 ]; then
        TRY=$((TRY+1)); echo "nessun Mac disponibile, tentativo $TRY"; sleep 180
        gh run rerun "$ID" -R "$R" --failed; sleep 45; continue
      fi
      break
    fi
  elif [ "$(gh api "repos/$R/actions/runs/$ID" -q .conclusion 2>/dev/null)" = startup_failure ]; then
    # Senza lavori non finirebbe mai: qui serve una run nuova.
    echo "GitHub non ha avviato la run"; exit 1
  fi
  sleep 20
done
echo "$J"
echo "$J" | awk '$3=="failure" && $5=="con-mac"{print $1,$4}' | while read -r n j; do
  echo "== $n"
  gh api "repos/$R/actions/jobs/$j/logs" 2>/dev/null | sed 's/^[0-9TZ:.-]* //' \
    | grep -E "error:|error -|failed \(|Failing|XCTAssert|Fatal|\*\* .* FAILED" | sort -u | cut -c1-330 | head -40
done
! echo "$J" | grep -qvE " completed success "
