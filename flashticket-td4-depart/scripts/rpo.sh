#!/usr/bin/env bash
# Calcule MTTD, RTO et RPO à partir de chronologie.csv et de la table restaurée.
# Usage : scripts/rpo.sh        (AWS CLI v2; source .env.example pour LocalStack)
# RPO = T0 - date de la dernière commande présente après restauration (createdAt, ISO 8601 UTC).
set -euo pipefail
if [ -n "${AWS_CMD:-}" ]; then
  read -r -a AWS <<< "$AWS_CMD"
else
  AWS=(aws)
  [ -z "${AWS_ENDPOINT_URL:-}" ] || AWS+=(--endpoint-url "$AWS_ENDPOINT_URL")
fi
file="${CHRONO_FILE:-chronologie.csv}"
table="${ORDERS_TABLE:-orders}"
get() { awk -F, -v s="$1" '$1==s {print $2}' "$file" | tail -1; }
t0=$(get T0); det=$(get detection); ver=$(get verification)
[ -n "$t0" ] || { echo "T0 absent de $file" >&2; exit 2; }
[ -z "$det" ] || echo "MTTD (détection - T0) : $(( det - t0 )) s"
[ -z "$ver" ] || echo "RTO  (vérification - T0) : $(( ver - t0 )) s ($(( (ver - t0) / 60 )) min)"
# Seules les commandes créées AVANT T0 comptent : celles de make smoke ou de la charge
# après la reprise sont plus récentes et donneraient un RPO négatif.
# Conversion ISO 8601 -> epoch en Python (date -d est propre à GNU, absent sous macOS).
res=$("${AWS[@]}" dynamodb scan --table-name "$table" --projection-expression createdAt --output json \
  | python3 -c '
import json, sys, datetime as d
t0 = int(sys.argv[1])
ep = lambda s: int(d.datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp())
items = json.load(sys.stdin).get("Items", [])
avant = [i["createdAt"]["S"] for i in items if i.get("createdAt", {}).get("S") and ep(i["createdAt"]["S"]) <= t0]
if avant:
    last = max(avant, key=ep)
    print(last, ep(last))
' "$t0")
if [ -z "$res" ]; then
  echo "RPO : aucune commande antérieure à T0 restaurée (données antérieures absentes ou table vide)"
else
  read -r last last_epoch <<< "$res"
  echo "Dernière commande antérieure à T0 présente : $last"
  echo "RPO  (T0 - dernière commande) : $(( t0 - last_epoch )) s"
fi
