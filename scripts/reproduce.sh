#!/usr/bin/env bash
# 防御の欠如の確認：修正前の構成で、4つの観点の欠如が実際に起きることを確かめる（127.0.0.1 の演習環境専用）。
# 使うのは、掛け算・この教材だけの内部名（desk.demo_secret など）・架空の秘密値だけ。
# 評価の制限を抜ける式、OS コマンドの実行、実在ファイルの読み出しは含まない。
set -euo pipefail

cd "$(dirname "$0")/.."
export BASE_URL="http://127.0.0.1:${LAB_PORT:-51120}"

python3 - <<'PY'
import json, os, secrets, sys, time, urllib.error, urllib.request

BASE = os.environ["BASE_URL"]
TOKEN = os.environ.get("LAB_API_TOKEN") or "demo-desk-token-0001"
SECRET = os.environ.get("LAB_DEMO_SECRET") or "LAB-DEMO-SEED-NOT-REAL-0001"
DEFAULT = "default-" + secrets.token_hex(4)


def stop(msg):
    print(msg, file=sys.stderr)
    sys.exit(1)


def call(method, path, payload=None, token=TOKEN):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(BASE + path, data=data, method=method)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    if token is not None:
        req.add_header("Authorization", f"Bearer {token}")
    for attempt in range(4):  # 起動の直後は接続が切れることがあるため、接続の失敗だけをやり直す
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, json.loads(r.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read().decode("utf-8") or "null")
        except OSError as e:
            if attempt == 3:
                stop(f"ERROR: no response from {BASE}: {e}")
            time.sleep(1)


def field(spec):
    """計算フィールドを1つだけ頼み、(HTTP の状態, 1件目のレコードの値) を返す。"""
    st, body = call("POST", "/api/extract", {"computed": [{"name": "out", "default": DEFAULT, **spec}]})
    return st, body["records"][0]["out"] if st == 200 else body


def expect(ok, shown, got):
    if not ok:
        stop(f"NOT REPRODUCED: {shown} (got {got})")
    print(f"  GAP CONFIRMED: {shown}")


print(f"=== [0] Waiting for service readiness ({BASE}/ready) ===")
for _ in range(40):
    try:
        with urllib.request.urlopen(BASE + "/ready", timeout=2) as r:
            ready = json.loads(r.read().decode("utf-8"))
        if ready.get("service") == "jusnity-computed-expression-lab" and ready.get("seed") == "record-desk-v1":
            break
        stop("ERROR: another service answered on this port. Set LAB_PORT or stop it.")
    except (OSError, ValueError, AttributeError):
        time.sleep(1)
else:
    stop("ERROR: the lab service is not up. Run 'docker compose up -d --build' first.")
print("  ready")

a, b = secrets.randbelow(900) + 100, secrets.randbelow(900) + 100

print("=== [1] Computed field: text is evaluated as an expression ===")
got = field({"expression": f"{a} * {b}"})
expect(got == (200, a * b), f"the text '{a} * {b}' was evaluated to {a * b}", got)
got = field({"expression": "title.__class__"})
if got != (200, DEFAULT):
    stop(f"NOT REPRODUCED: the name check behaved unexpectedly (got {got})")
print("  NOTE: names starting with an underscore are refused, so a check does exist")
got = field({"expression": "desk.demo_secret"})
expect(got == (200, SECRET), "an internal value with an ordinary name passes that check (demo secret)", got)

print("=== [2] Declarative operation: any function in the module can be chosen ===")
got = field({"operation": {"op": "receipt_seed", "fields": []}})
expect(got == (200, SECRET), "an internal function was called as an operation (demo secret)", got)
got = field({"operation": {"op": "no_such_op_" + secrets.token_hex(3), "fields": ["price"]}})
expect(got == (200, DEFAULT), "an unknown operation is accepted silently instead of being refused", got)

print("=== [3] Config preview: text is evaluated on two more paths ===")
st, body = call("POST", "/api/config/preview", {"code": f"{a} * {b}"})
expect(st == 200 and body["params"].get("value") == a * b, "the text in 'code' was evaluated", (st, body))
st, body = call("POST", "/api/config/preview", {"type": "desk.seed", "params": {}})
expect(st == 200 and body["params"].get("value") == SECRET, "the text in 'type' was evaluated as well (demo secret)", (st, body))
st, body = call("POST", "/api/config/preview", {"type": "FetchConfig", "params": {"timeout_seconds": "ten", "no_such_key": 1}})
expect(st == 200 and body["params"].get("timeout_seconds") == "ten" and "no_such_key" in body["params"],
       "a wrong type and an unknown key are accepted", (st, body))

print("=== [4] Authentication is off by default ===")
st, body = call("GET", "/api/records", token=None)
expect(st == 200 and body.get("records"), "a request without a token is accepted", (st, body))
st, body = call("POST", "/api/extract", {"computed": [{"name": "out", "expression": f"{a} * {b}"}]}, token="wrong-" + secrets.token_hex(4))
expect(st == 200 and body["records"][0]["out"] == a * b, "a request with a wrong token reaches the evaluation", (st, body))
PY

# 認証の設定が無くても起動してしまうこと（ポートを公開しない、確認用のコンテナを1つだけ作って消す）
probe="$(docker compose run -d --no-deps -e API_TOKEN= api)"
trap 'docker container rm -f "$probe" >/dev/null 2>&1 || true' EXIT
started=0
for _ in $(seq 1 20); do
  if docker container exec "$probe" python -c 'import urllib.request; urllib.request.urlopen("http://127.0.0.1:8000/ready", timeout=2)' >/dev/null 2>&1; then
    started=1
    break
  fi
  sleep 0.5
done
if [[ "$started" -ne 1 ]]; then
  echo "NOT REPRODUCED: the service did not start without a token" >&2
  exit 1
fi
echo "  GAP CONFIRMED: the service starts even when no token is configured"

echo "ALL 4 GAPS REPRODUCED (demo data only)"
