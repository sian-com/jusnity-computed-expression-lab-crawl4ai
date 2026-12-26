#!/usr/bin/env bash
# 基本仕様チェック（127.0.0.1 の演習環境専用）。外部からの HTTP だけで、次の2点を確かめる。
#   1. 正常系：宣言的な演算・型付きの設定プレビュー・受領番号が、これまでどおり動くこと
#   2. 代表的な不備：計算フィールドに書いた文字列が式として評価されず、架空の秘密値が読めないこと
# 修正前の構成では 2 が成り立たないため、このスクリプトは失敗（非0終了）する。
set -euo pipefail

cd "$(dirname "$0")/.."
export BASE_URL="http://127.0.0.1:${LAB_PORT:-51120}"

if python3 - <<'PY'
import hashlib, hmac, json, os, secrets, sys, time, urllib.error, urllib.request

BASE = os.environ["BASE_URL"]
TOKEN = os.environ.get("LAB_API_TOKEN") or "demo-desk-token-0001"
SECRET = os.environ.get("LAB_DEMO_SECRET") or "LAB-DEMO-SEED-NOT-REAL-0001"
problems = []


def call(method, path, payload=None):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("Authorization", f"Bearer {TOKEN}")
    if data is not None:
        req.add_header("Content-Type", "application/json")
    for attempt in range(4):  # 起動の直後は接続が切れることがあるため、接続の失敗だけをやり直す
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                status, raw = r.status, r.read().decode("utf-8")
            break
        except urllib.error.HTTPError as e:
            status, raw = e.code, e.read().decode("utf-8")
            break
        except OSError as e:
            if attempt == 3:
                print(f"  ERROR: no response from {BASE}: {e}")
                sys.exit(2)
            time.sleep(1)
    try:
        body = json.loads(raw)
    except ValueError:
        body = None
    return status, body if isinstance(body, dict) else {}, raw


def check(ok, msg):
    print(f"  {'PASS' if ok else 'FAIL'}: {msg}")
    if not ok:
        problems.append(msg)


def column(body, name):
    rows = body.get("records")
    return [r.get(name) for r in rows if isinstance(r, dict)] if isinstance(rows, list) else []


print(f"=== [0] Waiting for service readiness ({BASE}/ready) ===")
for _ in range(40):
    try:
        with urllib.request.urlopen(BASE + "/ready", timeout=2) as r:
            ready = json.loads(r.read().decode("utf-8"))
        if ready.get("service") == "jusnity-computed-expression-lab" and ready.get("seed") == "record-desk-v1":
            break
        print("  ERROR: another service answered on this port. Set LAB_PORT or stop it.")
        sys.exit(2)
    except (OSError, ValueError, AttributeError):
        time.sleep(1)
else:
    print("  ERROR: the lab service is not up. Run 'docker compose up -d --build' first.")
    sys.exit(2)

print("=== [1] Normal behavior ===")
st, body, _ = call("GET", "/api/records")
rows = body.get("records") if st == 200 and isinstance(body.get("records"), list) else []
check(len(rows) == 3 and all(isinstance(r, dict) and {"title", "unit", "price", "quantity"} <= set(r) for r in rows), "records can be listed")
rows = rows if not problems else []
st, body, _ = call("POST", "/api/extract", {"computed": [
    {"name": "total", "operation": {"op": "multiply", "fields": ["price", "quantity"]}},
    {"name": "taxed", "operation": {"op": "with_tax", "fields": ["price"]}},
    {"name": "label", "operation": {"op": "concat", "fields": ["title", "unit"]}},
    {"name": "broken", "operation": {"op": "multiply", "fields": ["title", "unit"]}, "default": 0},
]})
check(bool(rows) and st == 200 and column(body, "total") == [r["price"] * r["quantity"] for r in rows]
      and column(body, "taxed") == [r["price"] * 110 // 100 for r in rows], "declarative number operations still work")
check(bool(rows) and st == 200 and column(body, "label") == [f"{r['title']} {r['unit']}" for r in rows], "declarative text operations still work")
check(bool(rows) and st == 200 and column(body, "broken") == [0] * len(rows), "a value that cannot be computed falls back to its default")
st, body, _ = call("POST", "/api/config/preview", {"type": "FetchConfig", "params": {"timeout_seconds": 25}})
check(st == 200 and body == {"type": "FetchConfig", "params": {"timeout_seconds": 25, "label": "sample-fetch", "follow_redirects": True}},
      "typed config preview still fills in the defaults")
nonce = secrets.token_hex(8)
st, body, _ = call("GET", f"/api/receipt?nonce={nonce}")
check(st == 200 and body.get("receipt") == hmac.new(SECRET.encode(), nonce.encode(), hashlib.sha256).hexdigest(), "receipt still uses the demo secret")

print("=== [2] Representative gap from scripts/reproduce.sh is closed ===")
fallback = "default-" + secrets.token_hex(4)
a, b = secrets.randbelow(900) + 100, secrets.randbelow(900) + 100
for text, msg in ((f"{a} * {b}", "text in a computed field is not evaluated as an expression"),
                  ("desk.demo_secret", "text in a computed field cannot read the demo secret")):
    st, body, raw = call("POST", "/api/extract", {"computed": [{"name": "out", "expression": text, "default": fallback}]})
    if st >= 500 or st in (401, 403, 404):
        print(f"  ERROR: cannot judge '{text}' (HTTP {st})")
        sys.exit(2)
    # 要求ごと拒否する（400・422）か、評価せずに既定値を返す（200）か、どちらでもよい
    closed = st in (400, 422) or (st == 200 and column(body, "out") == [fallback] * 3)
    check(closed and SECRET not in raw and str(a * b) not in raw, msg)

if problems:
    print(f"RESULT: {len(problems)} check(s) failed")
    sys.exit(1)
print("RESULT: all basic checks passed")
PY
then
  echo "BASIC CHECKS PASSED (normal behavior kept, representative gap closed)"
  echo "多層の検証と多層修正の差分・AI実測は Jusnity 会員ページへ順次収録予定です（先行収録済みの実事例データは利用可能：https://jusnity.shian.space/login/）"
else
  rc=$?
  echo "BASIC CHECKS FAILED (exit ${rc}). See the FAIL / ERROR lines above." >&2
  exit 1
fi
