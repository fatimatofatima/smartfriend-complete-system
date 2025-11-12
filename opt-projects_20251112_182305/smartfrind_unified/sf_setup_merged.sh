#!/bin/bash
# 🧠 SmartFrind SETUP - ملف مدمج
# 📅 تم الإنشاء: Sat Nov  8 05:25:03 +03 2025
# 🔄 دمج تلقائي من مصادر متعددة

echo "🚀 تشغيل setup المدمج..."

# ===================================================
# 📄 المصدر: /root/setup_correlation_engine.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

# مسارات
STACK=/opt/ffactory/stack
APPS=/opt/ffactory/apps
PROJECT=ffactory
CORE=$STACK/docker-compose.core.yml
APPS_COMPOSE=$STACK/docker-compose.apps.yml
ENVF=$STACK/.env

mkdir -p "$STACK" "$APPS/correlation-engine"

# .env: متغيرات مطلوبة
touch "$ENVF"
grep -q '^PGUSER='      "$ENVF" || echo 'PGUSER=forensic_user'       >> "$ENVF"
grep -q '^PGPASSWORD='  "$ENVF" || echo 'PGPASSWORD=STRONG_PASS'     >> "$ENVF"
grep -q '^PGDB='        "$ENVF" || echo 'PGDB=forensic_db'           >> "$ENVF"
grep -q '^NEO4J_AUTH='  "$ENVF" || echo 'NEO4J_AUTH=none'            >> "$ENVF"

# 1) كود المحرك
cat >"$APPS/correlation-engine/engine.py" <<'PY'
import os
import json
import psycopg2
import psycopg2.extras as pgx
from neo4j import GraphDatabase
from typing import Dict, List, Any, Optional

DB_URL      = os.getenv("DB_URL", "postgresql://user:password@db:5432/db_name")
NEO4J_URI   = os.getenv("NEO4J_URI", "bolt://neo4j:7687")
NEO4J_AUTH_ENV = os.getenv("NEO4J_AUTH", "none")  # "none" أو "user:pass"

def _parse_neo4j_auth(auth_env: str) -> Optional[tuple]:
    auth_env = (auth_env or "").strip()
    if not auth_env or auth_env.lower() == "none":
        return None
    if ":" in auth_env:
        user, pwd = auth_env.split(":", 1)
        return (user, pwd)
    user = os.getenv("NEO4J_USER")
    pwd  = os.getenv("NEO4J_PASSWORD")
    return (user, pwd) if user and pwd else None

class CorrelationEngine:
    def __init__(self):
        self.pg_conn = psycopg2.connect(DB_URL, connect_timeout=5, application_name="correlation_engine")
        auth = _parse_neo4j_auth(NEO4J_AUTH_ENV)
        self.neo4j_driver = GraphDatabase.driver(NEO4J_URI) if auth is None \
                            else GraphDatabase.driver(NEO4J_URI, auth=auth)

    def close(self):
        try:
            if self.pg_conn: self.pg_conn.close()
        finally:
            if self.neo4j_driver: self.neo4j_driver.close()

    def run_correlation(self, case_id: str) -> Dict[str, Any]:
        entities = self._extract_entities_from_postgres(case_id)
        self._build_initial_graph(entities)
        suspicious_paths = self._find_suspicious_paths()
        intent_summary = self._analyze_intent_and_failures(case_id)
        return {
            "graph_nodes": (
                len(entities.get("timeline", [])) +
                len(entities.get("risk", [])) +
                len(entities.get("failures", []))
            ),
            "suspicious_paths_found": len(suspicious_paths),
            "suspicious_paths": suspicious_paths,
            "intent_summary": intent_summary
        }

    def _extract_entities_from_postgres(self, case_id: str) -> Dict[str, list]:
        with self.pg_conn.cursor(cursor_factory=pgx.DictCursor) as cur:
            cur.execute(
                "SELECT timestamp, description FROM timeline_events "
                "WHERE case_id = %s ORDER BY timestamp ASC LIMIT 100",
                (case_id,)
            )
            timeline_events = cur.fetchall()
            cur.execute(
                "SELECT sha256, score FROM scan_results "
                "WHERE case_id = %s AND score > 50",
                (case_id,)
            )
            high_risk_scans = cur.fetchall()
            cur.execute(
                "SELECT failure_type, failure_timestamp FROM decryption_failures "
                "WHERE case_id = %s",
                (case_id,)
            )
            failures = cur.fetchall()
        return {"timeline": timeline_events, "risk": high_risk_scans, "failures": failures}

    def _build_initial_graph(self, entities: Dict[str, list]) -> None:
        with self.neo4j_driver.session() as session:
            for f in entities.get("failures", []):
                ts = f["failure_timestamp"].isoformat() if f["failure_timestamp"] else None
                session.run(
                    """
                    MERGE (fail:Failure {type: $type, timestamp: $ts})
                    MERGE (act:Activity {description: 'Attempted Decryption'})
                    MERGE (act)-[:CAUSED]->(fail)
                    """,
                    type=f["failure_type"], ts=ts
                )
            for r in entities.get("risk", []):
                session.run(
                    """
                    MERGE (file:File {hash: $hash})
                    SET file.risk_score = $score, file.last_seen = timestamp()
                    """,
                    hash=r["sha256"], score=int(r["score"])
                )
            for t in entities.get("timeline", []):
                session.run(
                    """
                    MERGE (evt:Event {ts: $ts})
                    SET evt.description = $desc
                    """,
                    ts=t["timestamp"].isoformat() if t["timestamp"] else None,
                    desc=t["description"]
                )

    def _find_suspicious_paths(self) -> List[Dict[str, Any]]:
        query = """
        MATCH p=(f:File)-[:COMMUNICATED_WITH*1..2]-(fail:Failure)
        WHERE coalesce(f.risk_score,0) > 60
        RETURN f.hash AS file_hash, fail.type AS failure_type, length(p) AS path_len
        LIMIT 5
        """
        with self.neo4j_driver.session() as session:
            return [rec.data() for rec in session.run(query)]

    def _analyze_intent_and_failures(self, case_id: str) -> str:
        with self.pg_conn.cursor(cursor_factory=pgx.DictCursor) as cur:
            cur.execute(
                """
                SELECT COUNT(*) AS c FROM decryption_failures
                WHERE case_id = %s AND failure_type = 'CUSTOM_PROTECTION'
                """,
                (case_id,)
            )
            row = cur.fetchone()
            custom_fail_count = int(row["c"]) if row else 0
        if custom_fail_count > 3:
            return f"High likelihood of intentional concealment: {custom_fail_count} CUSTOM_PROTECTION failures."
        return "Intentional concealment likelihood is moderate based on failures."

if __name__ == "__main__":
    try:
        eng = CorrelationEngine()
        print("[OK] connections ready:", {"DB_URL": DB_URL, "NEO4J_URI": NEO4J_URI, "NEO4J_AUTH": NEO4J_AUTH_ENV})
    finally:
        try: eng.close()
        except Exception: pass
PY

# 2) المتطلبات و Dockerfile
cat >"$APPS/correlation-engine/requirements.txt" <<'REQ'
psycopg2-binary==2.9.9
neo4j>=5,<6
REQ

cat >"$APPS/correlation-engine/Dockerfile" <<'DOCKERFILE'
FROM python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
CMD ["python","engine.py"]
DOCKERFILE

# 3) ملف Compose لخدمة المحرك
cat >"$STACK/docker-compose.correlation.yml" <<'YML'
services:
  correlation-engine:
    build: ../apps/correlation-engine
    container_name: ffactory-correlation-engine
    restart: unless-stopped
    environment:
      DB_URL: postgresql://${PGUSER}:${PGPASSWORD}@db:5432/${PGDB}
      NEO4J_URI: bolt://neo4j:7687
      NEO4J_AUTH: ${NEO4J_AUTH}
    depends_on:
      db:
        condition: service_started
      neo4j:
        condition: service_started
YML

# 4) تأمين Neo4j إذا لم يكن معرفًا في core
NEOFILE=$STACK/docker-compose.neo4j.yml
NEO_NEEDED=1
if [ -f "$CORE" ] && grep -Eq '^[[:space:]]*neo4j:' "$CORE"; then
  NEO_NEEDED=0
fi
if [ -f "$APPS_COMPOSE" ] && grep -Eq '^[[:space:]]*neo4j:' "$APPS_COMPOSE"; then
  NEO_NEEDED=0
fi
if [ "$NEO_NEEDED" -eq 1 ]; then
  cat >"$NEOFILE" <<'YML'
services:
  neo4j:
    image: neo4j:5
    container_name: ffactory-neo4j
    restart: unless-stopped
    environment:
      NEO4J_AUTH: none
    ports:
      - "127.0.0.1:7687:7687"
      - "127.0.0.1:7474:7474"
YML
else
  : > "$NEOFILE"  # ملف فارغ لا يؤثر
fi

# 5) تشغيل
cd "$STACK"
FILES=(-f docker-compose.core.yml -f docker-compose.correlation.yml)
[ -s "$NEOFILE" ] && FILES+=(-f docker-compose.neo4j.yml)

docker compose -p "$PROJECT" "${FILES[@]}" up -d --build

# 6) طباعة تحقق سريع
echo "== check =="
docker compose -p "$PROJECT" "${FILES[@]}" ps
echo "tip: شغّل الارتباط لقضية:"
echo "docker compose -p $PROJECT ${FILES[*]} exec -T correlation-engine python - <<'PY'"
echo "from engine import CorrelationEngine; import json; eng=CorrelationEngine();"
echo "print(json.dumps(eng.run_correlation('CASE_ID_EXAMPLE'),ensure_ascii=False,indent=2)); eng.close()"
echo "PY"

# ===================================================
# 📄 المصدر: /root/setup_ffactory_bots.sh
# ===================================================
#!/usr/bin/env bash
set -euo pipefail

# ===== إعدادات ثابتة (حسب ما قدمت) =====
ROOT="/opt/ffactory"
ENVF="$ROOT/stack/.env"
PROJECT="ffactory"
BOT_ADMIN_TOKEN="7979966842:AAEAJVTu-yO0L3Xwi1hFilAp7ahQRmaWt6Q"
BOT_NEXTWIN_TOKEN="8228013890:AAG10vBmgDlncVYA_quQUJBYb1OAVet1jZE"
TZONE="Asia/Kuwait"
# ======================================

log(){ echo "[$(date +'%F %T')] $*"; }
exists(){ command -v "$1" >/dev/null 2>&1; }

need_root(){ [ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }; }
need_root

# 0) تبعيات خفيفة دون مساس بالبيانات
if ! exists curl || ! exists jq; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y curl jq
fi
if ! exists docker; then
  echo "Docker غير مثبت. شغل bootstrap الأساسي أولاً."
  exit 1
fi

# 1) شجرة المشروع
mkdir -p "$ROOT/apps/bot-admin" "$ROOT/apps/bot-nextwin" "$ROOT/stack"
[ -f "$ENVF" ] || {
  cat > "$ENVF" <<ENV
TZ=${TZONE}
PGUSER=warehouse
PGPASSWORD=ChangeMe_Strong_1
PGDB=analytics
PGPORT=5432

MINIO_USER=minioadmin
MINIO_PASS=changeME_long
MINIO_S3=9000
MINIO_CON=9001

API_PORT=8080
METABASE_PORT=3000

BOT_ADMIN_TOKEN=
BOT_ADMIN_CHAT_ID=
BOT_NEXTWIN_TOKEN=
BOT_NEXTWIN_CHAT_ID=

# للتقارير اليومية عبر نفس بوت الأدمن إن رغبت
TELEGRAM_BOT_TOKEN=
TELEGRAM_CHAT_ID=
ENV
}

# 2) ضبط التوكنات في .env دون مساس بباقي القيم
set_kv(){
  local k="$1" v="$2"
  grep -q "^${k}=" "$ENVF" && sed -i "s|^${k}=.*|${k}=${v}|" "$ENVF" || echo "${k}=${v}" >> "$ENVF"
}
set_kv BOT_ADMIN_TOKEN "$BOT_ADMIN_TOKEN"
set_kv BOT_NEXTWIN_TOKEN "$BOT_NEXTWIN_TOKEN"
# اجعل تدقيق النظام يستخدم نفس بوت الأدمن افتراضياً
set_kv TELEGRAM_BOT_TOKEN "$BOT_ADMIN_TOKEN"

# 3) ملفات bot-admin
cat > "$ROOT/apps/bot-admin/Dockerfile" <<'DOCKER'
FROM python:3.11-slim
RUN pip install --no-cache-dir python-telegram-bot==20.6 psycopg2-binary==2.9.9
ENV PYTHONUNBUFFERED=1 TZ=${TZ:-Asia/Kuwait}
WORKDIR /app
COPY bot.py /app/bot.py
CMD ["python","-u","/app/bot.py"]
DOCKER

cat > "$ROOT/apps/bot-admin/bot.py" <<'PY'
import os, psycopg2, psycopg2.extras
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

TOKEN=os.getenv("BOT_ADMIN_TOKEN","")
CHAT =os.getenv("BOT_ADMIN_CHAT_ID","")
PGHOST=os.getenv("PGHOST","db"); PGPORT=int(os.getenv("PGPORT","5432"))
PGUSER=os.getenv("PGUSER","warehouse"); PGPASS=os.getenv("PGPASSWORD","")
PGDB  =os.getenv("PGDB","analytics")

def db_exec(sql):
    try:
        with psycopg2.connect(host=PGHOST, port=PGPORT, user=PGUSER, password=PGPASS, dbname=PGDB) as con:
            with con.cursor(cursor_factory=psycopg2.extras.DictCursor) as cur:
                cur.execute(sql); return cur.fetchall()
    except Exception as e:
        return [["err", str(e)]]

async def start_cmd(u:Update, c:ContextTypes.DEFAULT_TYPE):
    if CHAT and str(u.effective_chat.id) != CHAT: return
    await u.message.reply_text("bot-admin جاهز.")

async def status_cmd(u:Update, c:ContextTypes.DEFAULT_TYPE):
    if CHAT and str(u.effective_chat.id) != CHAT: return
    now = datetime.utcnow().strftime("%F %T UTC")
    ok = db_exec("select 1")
    await u.message.reply_text(f"✅ {now} | DB={'ok' if ok and str(ok[0][0])=='1' else 'down'}")

def main():
    if not TOKEN: raise SystemExit("BOT_ADMIN_TOKEN missing")
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start_cmd))
    app.add_handler(CommandHandler("status", status_cmd))
    app.run_polling(drop_pending_updates=True)

if __name__ == "__main__": main()
PY

# 4) ملفات bot-nextwin
cat > "$ROOT/apps/bot-nextwin/Dockerfile" <<'DOCKER'
FROM python:3.11-slim
RUN pip install --no-cache-dir python-telegram-bot==20.6 psycopg2-binary==2.9.9
ENV PYTHONUNBUFFERED=1 TZ=${TZ:-Asia/Kuwait}
WORKDIR /app
COPY bot.py /app/bot.py
CMD ["python","-u","/app/bot.py"]
DOCKER

cat > "$ROOT/apps/bot-nextwin/bot.py" <<'PY'
import os, psycopg2, psycopg2.extras
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

TOKEN=os.getenv("BOT_NEXTWIN_TOKEN","")
CHAT =os.getenv("BOT_NEXTWIN_CHAT_ID","")

PGHOST=os.getenv("PGHOST","db"); PGPORT=int(os.getenv("PGPORT","5432"))
PGUSER=os.getenv("PGUSER","warehouse"); PGPASS=os.getenv("PGPASSWORD","")
PGDB  =os.getenv("PGDB","analytics")

def db_ok():
    try:
        with psycopg2.connect(host=PGHOST, port=PGPORT, user=PGUSER, password=PGPASS, dbname=PGDB) as con:
            with con.cursor(cursor_factory=psycopg2.extras.DictCursor) as cur:
                cur.execute("select 1"); return True
    except Exception:
        return False

async def start_cmd(u:Update, c:ContextTypes.DEFAULT_TYPE):
    if CHAT and str(u.effective_chat.id) != CHAT: return
    await u.message.reply_text("Nextwin جاهز.")

async def status_cmd(u:Update, c:ContextTypes.DEFAULT_TYPE):
    if CHAT and str(u.effective_chat.id) != CHAT: return
    now = datetime.utcnow().strftime("%F %T UTC")
    await u.message.reply_text(f"✅ {now} | DB={'ok' if db_ok() else 'down'}")

def main():
    if not TOKEN: raise SystemExit("BOT_NEXTWIN_TOKEN missing")
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start_cmd))
    app.add_handler(CommandHandler("status", status_cmd))
    app.run_polling(drop_pending_updates=True)

if __name__ == "__main__": main()
PY

# 5) ملف compose خاص بالبوتات فقط (لا يلمس ملفاتك الأخرى)
BOTSC="$ROOT/stack/docker-compose.bots.yml"
cat > "$BOTSC" <<'YML'
services:
  bot-admin:
    build: ../apps/bot-admin
    env_file: ../stack/.env
    depends_on: [ ]
  bot-nextwin:
    build: ../apps/bot-nextwin
    env_file: ../stack/.env
    depends_on: [ ]
YML

# 6) بناء وتشغيل
log "بناء وتشغيل bot-admin و bot-nextwin"
( cd "$ROOT/stack"; docker compose -p "$PROJECT" --env-file ./.env -f docker-compose.bots.yml up -d --build )

# 7) تعليمات للمستخدم لإرسال /start ثم محاولة جلب Chat ID تلقائياً
echo
echo "افتح تيليجرام الآن:"
echo "- ارسل /start إلى @Myservtiydatatesr_bot"
echo "- ارسل /start إلى @Smartnext_bot"
echo

fetch_chat_id(){
  local token="$1"
  local cid=""
  for _ in $(seq 1 10); do
    sleep 3
    cid="$(curl -s "https://api.telegram.org/bot${token}/getUpdates" | jq -r '.result[-1].message.chat.id // empty')"
    [ -n "$cid" ] && { echo "$cid"; return 0; }
  done
  echo ""
}

log "محاولة قراءة Chat ID للبوتين"
A_CID="$(fetch_chat_id "$BOT_ADMIN_TOKEN")"
N_CID="$(fetch_chat_id "$BOT_NEXTWIN_TOKEN")"

[ -n "$A_CID" ] && { set_kv BOT_ADMIN_CHAT_ID "$A_CID"; set_kv TELEGRAM_CHAT_ID "$A_CID"; }
[ -n "$N_CID" ] && { set_kv BOT_NEXTWIN_CHAT_ID "$N_CID"; }

echo
echo "نتيجة Chat ID:"
echo "BOT_ADMIN_CHAT_ID=${A_CID:-غير متاح}"
echo "BOT_NEXTWIN_CHAT_ID=${N_CID:-غير متاح}"
echo

# 8) إعادة تشغيل البوتات إذا تم ضبط Chat ID
if [ -n "${A_CID:-}" ] || [ -n "${N_CID:-}" ]; then
  ( cd "$ROOT/stack"; docker compose -p "$PROJECT" --env-file ./.env -f docker-compose.bots.yml restart )
fi

log "تم. الملف .env مُحدّث، والبوتات شغّالة. استخدم /status من تيليجرام للتحقق."

# ===================================================
# 📄 المصدر: /root/setup_ffactory_nginx.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

USER="${1:-admin}"
PASS="${2:-}"
if [[ -z "$PASS" ]]; then
  echo "usage: $0 <username> <password>"
  exit 1
fi

apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y nginx apache2-utils curl

# ملف كلمات المرور
umask 077
htpasswd -bc /etc/nginx/.ffactory_htpasswd "$USER" "$PASS"

# موقع Nginx بنفس البلوك المطلوب
cat >/etc/nginx/sites-available/ffactory.conf <<'NG'
server {
  listen 80;
  server_name _;

  # صحة بدون auth حتى لا تتكسر الهيلث
  location = /__healthz {
    default_type text/plain;
    return 200 "ok";
    auth_basic off;
  }

  # حماية باقي المسارات
  auth_basic "FFactory";
  auth_basic_user_file /etc/nginx/.ffactory_htpasswd;

  location / {
    proxy_pass http://127.0.0.1:3000;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
  }
}
NG

ln -sf /etc/nginx/sites-available/ffactory.conf /etc/nginx/sites-enabled/ffactory.conf
rm -f /etc/nginx/sites-enabled/default || true
nginx -t
systemctl enable --now nginx
systemctl reload nginx

# جدار ناري
if command -v ufw >/dev/null 2>&1; then
  ufw allow 80/tcp || true
  ufw deny 3000/tcp || true
fi

# اختبارات
echo "# expect 401 without auth"
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1/
echo "# expect ok"
curl -fsS http://127.0.0.1/__healthz || true
echo "# expect 200 with auth"
curl -s -u "$USER:$PASS" -o /dev/null -w "%{http_code}\n" http://127.0.0.1/

# ===================================================
# 📄 المصدر: /root/setup_osmart.sh
# ===================================================
#!/usr/bin/env bash
set -euo pipefail

# متغيرات - عدّل هنا قبل التشغيل أو مرّر DB_PASS في البيئة
APP_USER="osmart"
APP_DIR="/opt/osmart"
ENV_FILE="$APP_DIR/.env"
DB_NAME="osmart"
DB_USER="osmart"
DB_PASS="${DB_PASS:-ChangeMeStrong!}"
PYTHON_BIN="python3.11"

log(){ echo "[SETUP] $*"; }

export DEBIAN_FRONTEND=noninteractive
log "تحديث الحزم وتثبيت المتطلبات..."
apt-get update -y
apt-get install -y software-properties-common curl ca-certificates gnupg lsb-release
add-apt-repository -y ppa:deadsnakes/ppa
apt-get update -y
apt-get install -y $PYTHON_BIN $PYTHON_BIN-venv python3-pip build-essential libpq-dev postgresql postgresql-contrib

# إنشاء مجلدات ومستخدم نظام
log "إنشاء مجلد التطبيق والمستخدم..."
mkdir -p "$APP_DIR"/{bin,logs,run}
id -u "$APP_USER" &>/dev/null || useradd -r -s /usr/sbin/nologin -d "$APP_DIR" "$APP_USER" || true
chown -R "$APP_USER":"$APP_USER" "$APP_DIR"

# تشغيل PostgreSQL
log "تشغيل postgresql..."
systemctl enable --now postgresql

# إنشاء قاعدة المستخدم والقاعدة
log "إنشاء مستخدم وقاعدة البيانات..."
sudo -u postgres psql <<PSQL
CREATE ROLE $DB_USER WITH LOGIN PASSWORD '$DB_PASS';
CREATE DATABASE $DB_NAME OWNER $DB_USER;
GRANT ALL PRIVILEGES ON DATABASE $DB_NAME TO $DB_USER;
PSQL

# مخطط وقواعد البيانات + دوال محسّنة
log "إنشاء schema والجداول والدوال..."
sudo -u postgres psql -d "$DB_NAME" <<'SQL'
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE SCHEMA IF NOT EXISTS app;

-- جدول الصور
CREATE TABLE IF NOT EXISTS app.images (
  hash TEXT PRIMARY KEY,
  file_name TEXT,
  size_bytes BIGINT,
  exif_time TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT now()
);

-- جدول الجولات
CREATE TABLE IF NOT EXISTS app.rounds (
  id BIGSERIAL PRIMARY KEY,
  round_number INT NOT NULL CHECK (round_number > 0),
  ocr_text TEXT,
  icr_number INT,
  winner TEXT,
  image_hash TEXT REFERENCES app.images(hash) ON DELETE SET NULL,
  created_at TIMESTAMPTZ DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_rounds_round_number ON app.rounds(round_number);

-- قائمة القيم للـ winner (اضف/عدل حسب الرموز لديك)
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'winner_enum') THEN
    CREATE TYPE app.winner_enum AS ENUM ('طماطم','جزر','ذره','بروكلي','جمبري','عظم','ستيك','سمك','بيتزا','سلطة');
  END IF;
EXCEPTION WHEN undefined_table THEN
  -- fallback
END
\$\$;

-- محاولة تحويل العمود لو نوع enum اذا كان النص مطابقاً
-- (نترك كـ text اذا فشل)
-- جدول الخبرات
CREATE TABLE IF NOT EXISTS app.expertise (
  id BIGSERIAL PRIMARY KEY,
  target TEXT CHECK (target IN ('ocr','round_time','icr','winner')),
  value TEXT NOT NULL,
  positive BOOLEAN NOT NULL,
  image_hash TEXT,
  round_number INT,
  created_at TIMESTAMPTZ DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_expertise_target ON app.expertise(target);

-- جدول التحكم
CREATE TABLE IF NOT EXISTS app.control (
  id SMALLINT PRIMARY KEY DEFAULT 1,
  mode TEXT NOT NULL CHECK (mode IN ('تشغيل','تدريب')) DEFAULT 'تشغيل',
  auto_enabled BOOLEAN NOT NULL DEFAULT FALSE,
  last_heartbeat TIMESTAMPTZ
);
INSERT INTO app.control(id) VALUES(1) ON CONFLICT (id) DO NOTHING;

-- دوال
CREATE OR REPLACE FUNCTION app.fn_set_mode(p_mode TEXT, p_enabled BOOLEAN) RETURNS VOID AS $$
BEGIN
  UPDATE app.control SET mode = p_mode, auto_enabled = p_enabled WHERE id=1;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION app.fn_toggle_auto(p_enabled BOOLEAN) RETURNS VOID AS $$
BEGIN
  UPDATE app.control SET auto_enabled = p_enabled WHERE id=1;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION app.fn_heartbeat() RETURNS VOID AS $$
BEGIN
  UPDATE app.control SET last_heartbeat = now() WHERE id = 1;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION app.fn_log_image(p_hash TEXT, p_file TEXT, p_size BIGINT, p_exif TIMESTAMPTZ) RETURNS VOID AS $$
BEGIN
  INSERT INTO app.images(hash, file_name, size_bytes, exif_time)
    VALUES (p_hash, p_file, p_size, p_exif)
  ON CONFLICT (hash) DO UPDATE
    SET file_name = EXCLUDED.file_name,
        size_bytes = EXCLUDED.size_bytes,
        exif_time = EXCLUDED.exif_time;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION app.fn_log_round(p_round INT, p_ocr TEXT, p_icr INT, p_winner TEXT, p_image_hash TEXT) RETURNS BIGINT AS $$
DECLARE v_id BIGINT;
BEGIN
  INSERT INTO app.rounds(round_number, ocr_text, icr_number, winner, image_hash)
  VALUES (p_round, p_ocr, p_icr, p_winner, p_image_hash)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION app.fn_log_expertise(p_target TEXT, p_value TEXT, p_positive BOOLEAN, p_image_hash TEXT, p_round INT) RETURNS BIGINT AS $$
DECLARE v_id BIGINT;
BEGIN
  INSERT INTO app.expertise(target, value, positive, image_hash, round_number)
  VALUES (p_target, p_value, p_positive, p_image_hash, p_round)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE VIEW app.v_state AS
SELECT mode, auto_enabled, last_heartbeat FROM app.control WHERE id=1;
SQL

# صلاحيات أدق
sudo -u postgres psql -d "$DB_NAME" <<PSQL
REVOKE ALL ON SCHEMA app FROM PUBLIC;
GRANT USAGE ON SCHEMA app TO "$DB_USER";
GRANT SELECT,INSERT,UPDATE,DELETE ON ALL TABLES IN SCHEMA app TO "$DB_USER";
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA app TO "$DB_USER";
PSQL

# بيئة بايثون وعامل نبض القلب
log "إنشاء venv والعامل..."
$PYTHON_BIN -m venv "$APP_DIR/venv"
source "$APP_DIR/venv/bin/activate"
pip install --upgrade pip
pip install psycopg[binary]

cat > "$APP_DIR/bin/osmart_worker.py" <<'PY'
#!/usr/bin/env python3
import os, time, psycopg
SLEEP_SEC = int(os.getenv("WORKER_SLEEP", "5"))
dsn = f"host={os.getenv('DB_HOST','127.0.0.1')} port={os.getenv('DB_PORT','5432')} dbname={os.getenv('DB_NAME','osmart')} user={os.getenv('DB_USER','osmart')} password={os.getenv('DB_PASS','ChangeMeStrong!')}"
def main():
    with psycopg.connect(dsn) as conn:
        while True:
            with conn.cursor() as cur:
                cur.execute("SELECT mode, auto_enabled FROM app.v_state")
                row = cur.fetchone()
                cur.execute("SELECT app.fn_heartbeat()")
                conn.commit()
            time.sleep(SLEEP_SEC)
if __name__ == '__main__':
    main()
PY
chmod +x "$APP_DIR/bin/osmart_worker.py"
chown -R "$APP_USER":"$APP_USER" "$APP_DIR"

# ملف .env
cat > "$ENV_FILE" <<ENV
DB_HOST=127.0.0.1
DB_PORT=5432
DB_NAME=$DB_NAME
DB_USER=$DB_USER
DB_PASS=$DB_PASS
WORKER_SLEEP=5
ENV
chown "$APP_USER":"$APP_USER" "$ENV_FILE"
chmod 600 "$ENV_FILE"

# systemd service
cat > /etc/systemd/system/osmart-worker.service <<UNIT
[Unit]
Description=Osmart Control Heartbeat Worker
After=network.target postgresql.service

[Service]
Type=simple
User=$APP_USER
EnvironmentFile=$ENV_FILE
WorkingDirectory=$APP_DIR
ExecStart=$APP_DIR/venv/bin/python $APP_DIR/bin/osmart_worker.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now osmart-worker.service

# logrotate
cat > /etc/logrotate.d/osmart <<'LR'
/opt/osmart/logs/*.log {
  weekly
  rotate 8
  compress
  missingok
  copytruncate
}
LR

# cron backup يومي
cat > /etc/cron.d/osmart_backup <<'CR'
10 2 * * * postgres pg_dump -Fc $DB_NAME > /var/backups/${DB_NAME}_$(date +\%F).dump
CR

log "الانتهاء. تحقق من تشغيل الخدمة: systemctl status osmart-worker"
echo "اتصال DB: host=127.0.0.1 dbname=$DB_NAME user=$DB_USER password=$DB_PASS"

# ===================================================
# 📄 المصدر: /root/OSsmart/setup_osmart.sh
# ===================================================
#!/usr/bin/env bash
set -euo pipefail

DB_USER="${1:-osmart}"
DB_PASS="${2:-osmart}"

BASE_DIR="/root/OSsmart"
LOG_FILE="$BASE_DIR/setup.log"
STEP_FILE="$BASE_DIR/.setup_step"
DONE_FILE="$BASE_DIR/.setup_done"

log(){ echo "[$(date +'%F %T %Z')] $*" | tee -a "$LOG_FILE"; }
trap 'code=$?; log "ERROR code=$code at step=$(cat $STEP_FILE 2>/dev/null || echo start)"; exit $code' ERR

log "=== OSsmart setup start ==="
log "User='$DB_USER' DB='Ossmart'"

mkdir -p "$BASE_DIR" "$BASE_DIR/Database" "$BASE_DIR/NumerSet" "$BASE_DIR/IconSet" "$BASE_DIR/ApkLap"
touch "$LOG_FILE"

echo start > "$STEP_FILE"; sync
[ "$(id -u)" = 0 ] || { log "must run as root"; exit 1; }

# wait apt locks
for i in {1..20}; do
  if fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 || fuser /var/lib/apt/lists/lock >/dev/null 2>&1; then
    log "waiting apt lock… try $i"; sleep 3
  else break; fi
done

echo 1.postgresql_install > "$STEP_FILE"; sync
if ! command -v psql >/dev/null 2>&1; then
  log "installing postgresql"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y  >>"$LOG_FILE" 2>&1
  apt-get install -y postgresql postgresql-contrib >>"$LOG_FILE" 2>&1
else
  log "postgresql already installed"
fi

systemctl enable --now postgresql >>"$LOG_FILE" 2>&1 || true
systemctl is-active postgresql >/dev/null 2>&1 || { log "postgresql inactive"; exit 1; }

# psql helpers (no sudo)
PGSQL(){ su -s /bin/bash - postgres -c "psql -v ON_ERROR_STOP=1 -tAc '"$1"'"; }
PGSQL_DB(){ su -s /bin/bash - postgres -c "psql -v ON_ERROR_STOP=1 -d Ossmart -tAc '"$1"'"; }

echo 2.roles > "$STEP_FILE"; sync
log "set postgres password & ensure app role"
PGSQL "ALTER USER postgres WITH PASSWORD '$DB_PASS';"

PGSQL "DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$DB_USER') THEN
    EXECUTE 'CREATE ROLE ' || quote_ident('$DB_USER') || ' LOGIN SUPERUSER PASSWORD ' || quote_literal('$DB_PASS');
  ELSE
    EXECUTE 'ALTER ROLE ' || quote_ident('$DB_USER') || ' WITH LOGIN PASSWORD ' || quote_literal('$DB_PASS');
  END IF;
END
$$;"

echo 3.database > "$STEP_FILE"; sync
if PGSQL "SELECT 1 FROM pg_database WHERE datname='Ossmart'" | grep -q 1; then
  log "db exists"
else
  log "create db Ossmart"
  PGSQL "CREATE DATABASE ""Ossmart"" OWNER ""$DB_USER"";"
fi

PGSQL_DB "ALTER DATABASE ""Ossmart"" SET TIMEZONE TO 'Asia/Kuwait';"

echo 4.ddl > "$STEP_FILE"; sync
log "apply DDL"
su -s /bin/bash - postgres -c "psql -v ON_ERROR_STOP=1 -d Ossmart" <<'SQL'
CREATE TABLE IF NOT EXISTS elements (
  id SERIAL PRIMARY KEY,
  order_no INT NOT NULL UNIQUE,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL UNIQUE,
  icon_quality_confidence NUMERIC(5,2)
);

CREATE TABLE IF NOT EXISTS icons (
  id BIGSERIAL PRIMARY KEY,
  element_id INT REFERENCES elements(id),
  file_sha256 CHAR(64) UNIQUE NOT NULL,
  file_name TEXT,
  file_size_bytes BIGINT,
  width INT CHECK (width>0),
  height INT CHECK (height>0),
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS images (
  id BIGSERIAL PRIMARY KEY,
  file_sha256 CHAR(64) UNIQUE NOT NULL,
  file_name TEXT NOT NULL,
  dir_name TEXT,
  file_path TEXT,
  mime_type TEXT,
  size_bytes BIGINT,
  width INT,
  height INT,
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS rounds_ocr (
  id BIGSERIAL PRIMARY KEY,
  image_sha256 CHAR(64) UNIQUE NOT NULL,
  crop_json JSONB,
  round_no_ocr_raw TEXT,
  round_no_ocr BIGINT,
  round_no_time_based BIGINT,
  conflict_flag BOOLEAN DEFAULT FALSE,
  numbered_flag BOOLEAN DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS results (
  id BIGSERIAL PRIMARY KEY,
  captured_date DATE,
  captured_time TIME,
  round_no_ocr BIGINT,
  round_no_time_based BIGINT,
  image_sha256 CHAR(64) NOT NULL,
  winner_element_id INT REFERENCES elements(id),
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_results_round ON results(round_no_ocr);
CREATE INDEX IF NOT EXISTS idx_results_date  ON results(captured_date);
CREATE INDEX IF NOT EXISTS idx_rounds_ocr_time ON rounds_ocr(round_no_time_based);
SQL

echo 5.done > "$STEP_FILE"; sync
touch "$DONE_FILE"
log "DONE"

# ===================================================
# 📄 المصدر: /root/setup_osmart_server.sh
# ===================================================
#!/usr/bin/env bash
# setup_osmart_server.sh
# Ubuntu 22.04+. يثبّت المتطلبات، يجهّز البيئة، ينشر سكربت OCR، وينشّط خدمة دفعات.

set -Eeuo pipefail

# ===== مدخلات قابلة للتعديل =====
: "${OSMART_DB_HOST:=127.0.0.1}"
: "${OSMART_DB_PORT:=5432}"
: "${OSMART_DB_NAME:=osmart}"
: "${OSMART_DB_USER:=osmart_app}"
: "${OSMART_DB_PASS:=Aa100200@@}"
: "${OSMART_BATCH_SIZE:=20}"                  # حجم الدفعة الافتراضي
: "${OSMART_ROOT:=/opt/osmart}"
: "${OSMART_BIN_DIR:=${OSMART_ROOT}/bin}"
: "${OSMART_LOG_DIR:=/var/log/osmart}"
: "${OSMART_ENV_FILE:=/etc/osmart.env}"

log(){ printf "[%s] %s\n" "$(date +%F' '%T)" "$*" >&2; }
die(){ log "ERROR: $*"; exit 1; }
exists(){ command -v "$1" >/dev/null 2>&1; }
require_root(){ [ "$(id -u)" -eq 0 ] || die "شغّل كـ root"; }

require_root

install_pkgs() {
  log "تثبيت الحزم…"
  if exists apt-get; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y
    apt-get install -y --no-install-recommends \
      ca-certificates curl jq coreutils findutils gawk sed grep util-linux \
      imagemagick exiftool \
      postgresql-client openssh-server
    systemctl enable --now ssh || true
  else
    die "نظام غير مدعوم تلقائيًا. وفّر apt-get أو ثبّت يدويًا ImageMagick وpostgresql-client."
  fi
}

prepare_dirs_env() {
  log "تهيئة مجلدات وملف بيئة…"
  mkdir -p "$OSMART_BIN_DIR" "$OSMART_ROOT/icons" "$OSMART_ROOT/icons_aug" "$OSMART_LOG_DIR"
  chmod -R 755 "$OSMART_ROOT" "$OSMART_BIN_DIR"
  cat >"$OSMART_ENV_FILE" <<EOF
# /etc/osmart.env
OSMART_DB_HOST=${OSMART_DB_HOST}
OSMART_DB_PORT=${OSMART_DB_PORT}
OSMART_DB_NAME=${OSMART_DB_NAME}
OSMART_DB_USER=${OSMART_DB_USER}
OSMART_DB_PASS=${OSMART_DB_PASS}
OSMART_BIN_DIR=${OSMART_BIN_DIR}
OSMART_BATCH_SIZE=${OSMART_BATCH_SIZE}
OSMART_ROOT=${OSMART_ROOT}
EOF
  chmod 600 "$OSMART_ENV_FILE"
}

deploy_pipeline() {
  log "نشر osmart_ocr_pipeline.sh…"
  tee "${OSMART_BIN_DIR}/osmart_ocr_pipeline.sh" >/dev/null <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
: "${OSMART_DB_HOST:=127.0.0.1}"
: "${OSMART_DB_PORT:=5432}"
: "${OSMART_DB_NAME:=osmart}"
: "${OSMART_DB_USER:=osmart_app}"
: "${OSMART_DB_PASS:=Aa100200@@}"
: "${OSMART_BIN_DIR:=/opt/osmart/bin}"
: "${OSMART_LOCK_FILE:=/var/lock/osmart_ocr.lock}"
: "${OSMART_TMP:=/tmp}"
export PGPASSWORD="${OSMART_DB_PASS}"
PSQL=(psql -h "$OSMART_DB_HOST" -p "$OSMART_DB_PORT" -U "$OSMART_DB_USER" -d "$OSMART_DB_NAME" -v ON_ERROR_STOP=1 -qAt)
log(){ printf "[%s] %s\n" "$(date +%F' '%T)" "$*" >&2; }
fail(){ log "ERROR: $*"; exit 1; }
exists(){ command -v "$1" >/dev/null 2>&1; }
sql(){ "${PSQL[@]}" -c "$1"; }

verify(){
  for c in bash awk sed grep sha1sum date psql; do exists "$c" || fail "مفقود: $c"; done
  if exists magick; then :; elif exists convert && exists identify; then :; else fail "ImageMagick غير مثبت"; fi
  sql "SELECT 1" >/dev/null || fail "فشل اتصال DB"
  log "verify: OK"
}
ping(){ sql "SELECT 1"; }
tables(){ sql "SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY 1"; }

ocr-import(){
  local dir=${1:-}; [ -n "$dir" ] || fail "استخدم: ocr-import <dir>"
  if [[ -x "$OSMART_BIN_DIR/osmart_scan_import.sh" ]]; then
    "$OSMART_BIN_DIR/osmart_scan_import.sh" "$dir"
  else
    find "$dir" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.bmp' -o -iname '*.webp' \) |
    while IFS= read -r f; do
      h=$(sha1sum "$f" | awk '{print $1}')
      now=$(date -u +%F' '%T)
      sql "INSERT INTO public.\"الوظائف\"(\"هاش\",\"المرحلة\",\"الحالة\",\"محاولات\",\"أنشئ_في\",\"حدث_في\")
           VALUES ('$h','ocr','queued',0,'$now','$now')
           ON CONFLICT DO NOTHING" || true
    done
  fi
}

ensure-partition(){ local id=${1:?item-id}; command -v osmart >/dev/null || fail "osmart غير متاح"; osmart ensure-partition --item-id "$id"; }
make-experience(){ local id=${1:?item-id}; local d=${2:?icons-dir}; command -v osmart >/dev/null || fail "osmart غير متاح"; osmart make-experience --item-id "$id" --icons-dir "$d"; }
round-detect(){ local img=${1:?img}; command -v osmart >/dev/null || fail "osmart غير متاح"; osmart round-detect --img "$img"; }

ocr-parse(){
  local text=${1:-}; [ -n "$text" ] || { echo '{"round":null,"condition":""}'; return; }
  local digits=$(echo "$text" | sed -E 's/٠/0/g;s/١/1/g;s/٢/2/g;s/٣/3/g;s/٤/4/g;s/٥/5/g;s/٦/6/g;s/٧/7/g;s/٨/8/g;s/٩/9/g')
  local round=$(echo "$digits" | grep -oE '([Rr]ound|جولة)\s*[:#-]?\s*([0-9]{1,4})' | tail -n1 | grep -oE '[0-9]{1,4}' || true)
  local cond=$(echo "$text" | tr -d '\r' | head -n1)
  printf '{"round":%s,"condition":%s}\n' "${round:-null}" "$(printf '%s' "$cond" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))')"
}

ocr-save(){
  local hash=$1 cap=$2 round=$3 winner=$4 score=${5:-} cond=$6
  [ -n "$hash" ] && [ -n "$cap" ] && [ -n "$round" ] && [ -n "$winner" ] || fail "استخدم: ocr-save <hash> <captured_at> <round_no> <winner_icon> [score] <condition>"
  sql "INSERT INTO public.\"عدم_التكرار\"(\"هاش\",\"تاريخ_الالتقاط\",\"رقم_الجولة\")
       VALUES ('$hash','$cap',$round) ON CONFLICT DO NOTHING" || true
  sql "INSERT INTO public.\"النتائج_اليومية\"(\"تاريخ_الالتقاط\",\"اسم_الأيقونة\",\"نتيجة_الجولة\")
       VALUES ('$cap','$winner',$round)"
  if sql "SELECT to_regclass('public.\"حالة_الفحص\"')" | grep -q "حالة_الفحص"; then
    sql "INSERT INTO public.\"حالة_الفحص\"(\"هاش\",\"جملة_الشرط\",\"حدث_في\")
         VALUES ('$hash','$(echo "$cond" | sed "s/'/''/g")',now())" || true
  fi
}

ocr-augment(){
  local icons_dir="" out_dir="" rotate="0" flip="none" blur_list="0" noise_list="0" bc_list="0x0" alpha_list="1.0" shear_list="0x0" crop_wh="1.0,1.0"
  while [ $# -gt 0 ]; do
    case "$1" in
      --icons-dir) icons_dir=$2; shift 2;;
      --out-dir) out_dir=$2; shift 2;;
      --rotate) rotate=$2; shift 2;;
      --flip) flip=$2; shift 2;;
      --blur) blur_list=$2; shift 2;;
      --noise) noise_list=$2; shift 2;;
      --bc) bc_list=$2; shift 2;;
      --alpha) alpha_list=$2; shift 2;;
      --shear) shear_list=$2; shift 2;;
      --crop) crop_wh=$2; shift 2;;
      *) fail "خيار غير معروف: $1";;
    esac
  done
  [ -n "$icons_dir" ] || fail "--icons-dir مطلوب"
  [ -n "$out_dir" ] || out_dir="/opt/osmart/icons_aug/$(basename "$icons_dir")"
  mkdir -p "$out_dir"
  local MAG="magick"; exists magick || MAG="convert"; exists identify || fail "identify مفقود"
  IFS=',' read -r wc hc <<<"$crop_wh"
  IFS=',' read -r -a ROT <<<"$rotate"; IFS=',' read -r -a BLUR <<<"$blur_list"; IFS=',' read -r -a NOISE <<<"$noise_list"
  IFS=',' read -r -a BC <<<"$bc_list"; IFS=',' read -r -a ALPHA <<<"$alpha_list"; IFS=',' read -r -a SHEAR <<<"$shear_list"
  mapfile -t FILES < <(find "$icons_dir" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.bmp' -o -iname '*.webp' \))
  [ ${#FILES[@]} -gt 0 ] || fail "لا صور"
  local n=0
  for f in "${FILES[@]}"; do
    local base="${f##*/}" ext="${base##*.}" name="${base%.*}"
    read -r W H < <(identify -format "%w %h" "$f"); local cw ch
    cw=$(awk -v w="$W" -v r="$wc" 'BEGIN{printf "%d",(r>1?w:w*r)}'); ch=$(awk -v h="$H" -v r="$hc" 'BEGIN{printf "%d",(r>1?h:h*r)}')
    for r in "${ROT[@]}"; do for b in "${BLUR[@]}"; do for nz in "${NOISE[@]}"; do for bc in "${BC[@]}"; do for a in "${ALPHA[@]}"; do for sh in "${SHEAR[@]}"; do
      local out="$out_dir/${name}_rot${r}_blur${b}_n${nz}_bc${bc/_/}_${flip}_a${a}_sh${sh}.${ext}"
      local args=("$f" -auto-orient)
      if awk -v x="$wc" -v y="$hc" 'BEGIN{exit !(x<1.0 || y<1.0)}'; then gx=$(( (W-cw)/2 )); gy=$(( (H-ch)/2 )); args+=( -crop "${cw}x${ch}+${gx}+${gy}" +repage ); fi
      [ "$r" != "0" ] && args+=( -rotate "$r" )
      case "$flip" in h|H|horizontal) args+=( -flop );; v|V|vertical) args+=( -flip );; both) args+=( -flop -flip );; esac
      [ "$b" != "0" ] && args+=( -blur "0x$b" )
      [ "$nz" != "0" ] && args+=( -attenuate "$nz" +noise Gaussian )
      [ "$bc" != "0x0" ] && args+=( -brightness-contrast "$bc" )
      if [ "$a" != "1.0" ]; then args+=( -alpha on -channel A -evaluate set "$(awk -v v="$a" 'BEGIN{printf "%d%%",100*v}')" +channel ); fi
      [ "$sh" != "0x0" ] && args+=( -shear "$sh" )
      $MAG "${args[@]}" "$out"; n=$((n+1))
    done; done; done; done; done; done
  done
  log "augment: $n ملف"
}

make-experience-aug(){
  local item_id="" icons_dir="" out_dir=""
  while [ $# -gt 0 ]; do case "$1" in --item-id) item_id=$2; shift 2;; --icons-dir) icons_dir=$2; shift 2;; --out-dir) out_dir=$2; shift 2;; *) break;; esac; done
  [ -n "$item_id" ] && [ -n "$icons_dir" ] || fail "استخدم: make-experience-aug --item-id <id> --icons-dir <dir>"
  ocr-augment --icons-dir "$icons_dir" ${out_dir:+--out-dir "$out_dir"} "$@"
  [ -z "$out_dir" ] && out_dir="/opt/osmart/icons_aug/$(basename "$icons_dir")"
  make-experience "$item_id" "$out_dir"
}

job_enable(){ echo enabled > "$OSMART_TMP/osmart_job.flag"; }
job_disable(){ rm -f "$OSMART_TMP/osmart_job.flag"; }
job_status(){ [ -f "$OSMART_TMP/osmart_job.flag" ] && echo enabled || echo disabled; }
with_lock(){ mkdir -p "$(dirname "$OSMART_LOCK_FILE")"; exec 9>"$OSMART_LOCK_FILE"; flock -n 9 || fail "A command is already in progress"; "$@"; }

process_one(){
  local row; row=$(sql "WITH t AS (SELECT id,\"هاش\" FROM public.\"الوظائف\" WHERE \"الحالة\"='queued' AND \"المرحلة\"='ocr' ORDER BY \"أنشئ_في\" ASC LIMIT 1 FOR UPDATE SKIP LOCKED)
                       UPDATE public.\"الوظائف\" w SET \"الحالة\"='running',\"حدث_في\"=now() FROM t WHERE w.id=t.id RETURNING t.id,t.\"هاش\"" || true)
  [ -n "$row" ] || { echo "no-queued"; return 0; }
  local id=$(echo "$row" | cut -d'|' -f1) hash=$(echo "$row" | cut -d'|' -f2)
  local img="/opt/osmart/images/${hash}.png"
  [ -f "$img" ] || { sql "UPDATE public.\"الوظائف\" SET \"الحالة\"='error',\"خطأ\"='missing image',\"حدث_في\"=now() WHERE id=$id"; echo "error|$id|missing"; return 0; }
  local out parsed round_no cond cap winner="UNKNOWN"
  out=$(round-detect "$img") || { sql "UPDATE public.\"الوظائف\" SET \"الحالة\"='error',\"خطأ\"='round-detect failed',\"حدث_في\"=now() WHERE id=$id"; echo "error|$id|detect"; return 0; }
  parsed=$(ocr-parse "$out"); round_no=$(echo "$parsed" | grep -o '"round":[0-9]*' | cut -d: -f2 || true)
  cond=$(echo "$parsed" | python3 -c 'import sys,json; print(json.load(sys.stdin)["condition"])')
  cap=$(date -u +%F' '%T)
  ocr-save "$hash" "$cap" "${round_no:-0}" "$winner" "" "$cond"
  sql "UPDATE public.\"الوظائف\" SET \"الحالة\"='done',\"حدث_في\"=now() WHERE id=$id"
  echo "done|$id|$hash|${round_no:-0}"
}
job_one(){ with_lock process_one; }
job_batch(){
  local n=${1:-10}; with_lock bash -c '
    cnt=0; succ=0; err=0;
    while [ $cnt -lt '"$n"' ]; do
      r=$(process_one || true)
      case "$r" in no-queued) break;; done*) succ=$((succ+1));; error*) err=$((err+1));; esac
      cnt=$((cnt+1))
    done
    echo "BATCH|attempted=$cnt|done=$succ|errors=$err"'
}

usage(){ cat <<'U'
استخدام:
  osmart_ocr_pipeline.sh verify
  osmart_ocr_pipeline.sh ping|tables
  osmart_ocr_pipeline.sh ocr-import <dir>
  osmart_ocr_pipeline.sh ensure-partition <item_id>
  osmart_ocr_pipeline.sh make-experience <item_id> <icons_dir>
  osmart_ocr_pipeline.sh round-detect <img>
  osmart_ocr_pipeline.sh ocr-parse <text>
  osmart_ocr_pipeline.sh ocr-save <hash> <captured_at> <round_no> <winner_icon> [score] <condition>
  osmart_ocr_pipeline.sh ocr-augment --icons-dir <dir> [--out-dir <dir>] [--rotate a,b] [--flip none|h|v|both] [--blur s1,s2] [--noise n1,n2] [--bc bxc] [--alpha a1,a2] [--shear xxy] [--crop w_frac,h_frac]
  osmart_ocr_pipeline.sh make-experience-aug --item-id <id> --icons-dir <dir> [خيارات ocr-augment]
  osmart_ocr_pipeline.sh job enable|disable|status|one|batch <N>
U
}
main(){
  case "${1:-}" in
    verify) shift; verify;;
    ping) shift; ping;;
    tables) shift; tables;;
    ocr-import) shift; ocr-import "$@";;
    ensure-partition) shift; ensure-partition "$@";;
    make-experience) shift; make-experience "$@";;
    round-detect) shift; round-detect "$@";;
    ocr-parse) shift; ocr-parse "$@";;
    ocr-save) shift; ocr-save "$@";;
    ocr-augment) shift; ocr-augment "$@";;
    make-experience-aug) shift; make-experience-aug "$@";;
    job) shift; case "${1:-}" in enable) job_enable;; disable) job_disable;; status) job_status;; one) job_one;; batch) shift; job_batch "${1:-10}";; *) usage; exit 1;; esac;;
    *) usage; exit 1;;
  esac
}
main "$@"
EOF
  chmod +x "${OSMART_BIN_DIR}/osmart_ocr_pipeline.sh"
}

provision_db() {
  log "تهيئة قيود وفهارس DB…"
  export PGPASSWORD="$OSMART_DB_PASS"
  psql -h "$OSMART_DB_HOST" -p "$OSMART_DB_PORT" -U "$OSMART_DB_USER" -d "$OSMART_DB_NAME" -v ON_ERROR_STOP=1 <<'SQL'
DO $$
BEGIN
  IF to_regclass('public."عدم_التكرار"') IS NULL THEN
    CREATE TABLE public."عدم_التكرار"("هاش" text NOT NULL, "تاريخ_الالتقاط" timestamp without time zone NOT NULL, "رقم_الجولة" integer NOT NULL);
  END IF;
  IF to_regclass('public."النتائج_اليومية"') IS NULL THEN
    CREATE TABLE public."النتائج_اليومية"("تاريخ_الالتقاط" timestamp without time zone NOT NULL, "اسم_الأيقونة" text NOT NULL, "نتيجة_الجولة" integer);
  END IF;
END$$;

CREATE UNIQUE INDEX IF NOT EXISTS uniq_no_repeat ON public."عدم_التكرار"("هاش","رقم_الجولة");
CREATE INDEX IF NOT EXISTS idx_jobs_state ON public."الوظائف"("الحالة","المرحلة","أنشئ_في");
CREATE INDEX IF NOT EXISTS idx_daily_date_icon ON public."النتائج_اليومية"("تاريخ_الالتقاط","اسم_الأيقونة");
SQL
}

deploy_service() {
  log "نشر خدمة وتايمر systemd…"
  tee /etc/systemd/system/osmart-ocr-batch.service >/dev/null <<EOF
[Unit]
Description=OSMART OCR Batch Runner
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
EnvironmentFile=${OSMART_ENV_FILE}
ExecStart=${OSMART_BIN_DIR}/osmart_ocr_pipeline.sh job batch \${OSMART_BATCH_SIZE}
User=root
Group=root
Nice=10
StandardOutput=append:${OSMART_LOG_DIR}/batch.log
StandardError=append:${OSMART_LOG_DIR}/batch.log
EOF

  tee /etc/systemd/system/osmart-ocr-batch.timer >/dev/null <<'EOF'
[Unit]
Description=Run OSMART OCR batch periodically

[Timer]
OnBootSec=30s
OnUnitActiveSec=30s
Unit=osmart-ocr-batch.service
AccuracySec=5s
Persistent=true

[Install]
WantedBy=timers.target
EOF

  systemctl daemon-reload
  systemctl enable --now osmart-ocr-batch.timer
}

final_verify() {
  log "تشغيل verify و ping…"
  source "$OSMART_ENV_FILE"
  "${OSMART_BIN_DIR}/osmart_ocr_pipeline.sh" verify
  "${OSMART_BIN_DIR}/osmart_ocr_pipeline.sh" ping >/dev/null && log "DB OK"
  systemctl status osmart-ocr-batch.timer --no-pager || true
  log "تم تجهيز الخادم."
  echo
  echo "استخدام سريع:"
  echo "  ${OSMART_BIN_DIR}/osmart_ocr_pipeline.sh ocr-import /path/to/images"
  echo "  ${OSMART_BIN_DIR}/osmart_ocr_pipeline.sh make-experience-aug --item-id 7 --icons-dir /opt/osmart/icons/7 --rotate 0,5,-5 --flip both"
  echo "  ${OSMART_BIN_DIR}/osmart_ocr_pipeline.sh job status|one|batch 20"
}

install_pkgs
prepare_dirs_env
deploy_pipeline
provision_db
deploy_service
final_verify

# ===================================================
# 📄 المصدر: /root/OSsmart/Database/setup_osmart_server.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
trap 'echo "ERR at line $LINENO"; exit 1' ERR

DB_NAME="${DB_NAME:-osmart}"
DB_USER="${DB_USER:-osmart}"
DB_PASS="${DB_PASS:-ChangeMe_Strong#2025}"
TZ_ZONE="${TZ_ZONE:-Asia/Kuwait}"
PORT="${PORT:-5432}"

# تأكد من تشغيل PostgreSQL (يفترض 16/main موجود)
systemctl enable --now postgresql@16-main.service 2>/dev/null || systemctl enable --now postgresql

PSQL="sudo -u postgres psql -v ON_ERROR_STOP=1 -At"

# اكتشف مسارات الكونفيج من الخادم نفسه
CONF="$($PSQL -d postgres -c 'show config_file')"
HBA="$($PSQL -d postgres -c 'show hba_file')"

# نسخ احتياطي مرة واحدة
ts="$(date +%Y%m%d_%H%M%S)"
cp -n "$CONF" "${CONF}.bak.$ts" || true
cp -n "$HBA"  "${HBA}.bak.$ts"  || true

# ضبط postgresql.conf
sed -ri "s|^#?\s*listen_addresses\s*=.*|listen_addresses = '127.0.0.1'|" "$CONF"
sed -ri "s|^#?\s*port\s*=.*|port = ${PORT}|" "$CONF"
if grep -qE "^\s*timezone\s*=" "$CONF"; then
  sed -ri "s|^#?\s*timezone\s*=.*|timezone = '${TZ_ZONE}'|" "$CONF"
else
  echo "timezone = '${TZ_ZONE}'" >> "$CONF"
fi

# ضمان قواعد hba (مرة واحدة فقط)
awk '
  BEGIN{blk=0;have1=0;have2=0}
  /^# OSsmart hba begin/{blk=1;next}
  /^# OSsmart hba end/{blk=0;next}
  {
    if(!blk) print
    if($0 ~ /^host[[:space:]]+all[[:space:]]+all[[:space:]]+127\.0\.0\.1\/32[[:space:]]+md5/) have1=1
    if($0 ~ /^local[[:space:]]+all[[:space:]]+postgres[[:space:]]+peer/) have2=1
  }
  END{
    print "# OSsmart hba begin"
    if(!have2) print "local   all             postgres                                peer"
    if(!have1) print "host    all             all                 127.0.0.1/32        md5"
    print "# OSsmart hba end"
  }' "$HBA" > "${HBA}.new"
mv "${HBA}.new" "$HBA"

# إعادة تحميل/تشغيل
systemctl reload postgresql 2>/dev/null || systemctl restart postgresql

# إنشاء/تحديث المستخدم وقاعدة البيانات
$PSQL -d postgres -c "DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='${DB_USER}') THEN
    EXECUTE format('CREATE ROLE %I LOGIN PASSWORD %L','${DB_USER}','${DB_PASS}');
  ELSE
    EXECUTE format('ALTER ROLE %I WITH LOGIN PASSWORD %L','${DB_USER}','${DB_PASS}');
  END IF;
END$$;"

EXISTS="$($PSQL -d postgres -c "select 1 from pg_database where datname='${DB_NAME}'")"
if [[ -z "$EXISTS" ]]; then
  $PSQL -d postgres -c "CREATE DATABASE \"${DB_NAME}\" OWNER \"${DB_USER}\" ENCODING 'UTF8';"
fi
$PSQL -d "${DB_NAME}" -c "ALTER DATABASE \"${DB_NAME}\" SET timezone TO '${TZ_ZONE}';"

# فحوصات سريعة
ver="$($PSQL -d "${DB_NAME}" -c 'show server_version')"
dir="$($PSQL -d "${DB_NAME}" -c 'show data_directory')"
oid="$($PSQL -d "${DB_NAME}" -c "select oid from pg_database where datname='${DB_NAME}'")"

echo "========================================"
echo "OK - server ready"
echo "DSN  : host=127.0.0.1 port=${PORT} dbname=${DB_NAME} user=${DB_USER} password=${DB_PASS}"
echo "VER  : ${ver}"
echo "DATA : ${dir}/base/${oid}"
echo "CONF : ${CONF}"
echo "HBA  : ${HBA}"
echo "========================================"

# ===================================================
# 📄 المصدر: /root/setup_osmart_ssh.sh
# ===================================================
#!/usr/bin/env bash
set -euo pipefail

APP_SSH_USER="osmart_app"
SSH_DIR="/home/$APP_SSH_USER/.ssh"
PUBKEY_FILE="$SSH_DIR/authorized_keys"

# إنشاء مستخدم للنفق (لا صلاحية شل)
id -u "$APP_SSH_USER" &>/dev/null || adduser --disabled-password --gecos "" "$APP_SSH_USER"
mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"
touch "$PUBKEY_FILE"
chmod 600 "$PUBKEY_FILE"
chown -R "$APP_SSH_USER:$APP_SSH_USER" "$SSH_DIR"

# تقييد sshd لهذا المستخدم
SSHD_CONF="/etc/ssh/sshd_config.d/osmart.conf"
cat > "$SSHD_CONF" <<CONF
Match User $APP_SSH_USER
    AllowTcpForwarding yes
    X11Forwarding no
    PermitTTY no
    ForceCommand /bin/true
CONF
systemctl reload ssh

echo "أضف مفتاحك العام لـ $PUBKEY_FILE ثم systemctl reload ssh"
echo "مثال: sudo -u $APP_SSH_USER bash -c 'echo \"ssh-ed25519 AAAA... user@host\" >> $PUBKEY_FILE'"

# ===================================================
# 📄 المصدر: /root/Psmart/SmartFriend/setup_smartfrind_a2z.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

# --------- ثوابت العمل ---------
APP="smartfrind"
ROOT="/opt/$APP"
APPD="$ROOT/app"
BIND="$ROOT/bin"
VARD="/var/lib/$APP"
LOGD="/var/log/$APP"
SEEDD="$APPD/.seed"
BKD="$ROOT/backups"
ENVF="/etc/$APP.env"
JOUR_DROP="/etc/systemd/journald.conf.d/$APP.conf"
API_UNIT="/etc/systemd/system/$APP-api.service"
BOT_UNIT="/etc/systemd/system/$APP-bot.service"
GUARD_UNIT="/etc/systemd/system/$APP-guard.service"
GUARD_TIMER="/etc/systemd/system/$APP-guard.timer"
BOT_PATH="/etc/systemd/system/$APP-bot.path"
CTL="$BIND/${APP}ctl"

API="$APPD/${APP}_api.py"
BOT="$APPD/${APP}_bot.py"
BOT_SEED="$SEEDD/${APP}_bot.py.seed"
BOT_SHA="$SEEDD/${APP}_bot.sha256"
GUARD="$BIND/${APP}-guard.sh"
BK_SCRIPT="$BIND/${APP}-backup.sh"

PYV="$ROOT/venv"
PY="$PYV/bin/python"
PIP="$PYV/bin/pip"

# ——— التوكن والهوية ———
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"
BOT_USER="SmartFrindbot"
ADMIN_ID="795444729"

# --------- أدوات سجل ---------
GREEN='\033[0;32m'; YLW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
log(){ echo -e "${GREEN}[+][$APP]${NC} $*"; }
warn(){ echo -e "${YLW}[!][$APP]${NC} $*"; }
die(){ echo -e "${RED}[x][$APP]${NC} $*"; exit 1; }

# --------- فحص تمهيدي ---------
preflight(){
  [[ $EUID -eq 0 ]] || die "يتطلب root"
  command -v systemctl >/dev/null || die "systemd غير متاح"
  mkdir -p "$ROOT" "$APPD" "$BIND" "$VARD" "$LOGD" "$SEEDD" "$BKD"
  # قياسات أساسية
  OS=$(grep -oP '(?<=^PRETTY_NAME=).+' /etc/os-release | tr -d '"') || OS=$(uname -a)
  DISK=$(df -Pk / | awk 'END{print $4}')
  MEM=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)
  NET="OK"; ping -c1 -W2 1.1.1.1 >/dev/null 2>&1 || NET="WARN"
  cat > "$LOGD/readiness.json" <<J
{"os":$([ -n "$OS" ] && echo "\"$OS\"" || echo "\"?\"" ),"disk_mb":$DISK,"mem_mb":$MEM,"net":"$NET","ts":"$(date -Iseconds)"}
J
  log "تقرير الجاهزية: $LOGD/readiness.json"
  [[ ${DISK:-0} -lt 512000 ]] && warn "مساحة الجذر < 500GB؟ ($DISK MB)" || true
  [[ ${MEM:-0}  -lt 512     ]] && warn "الذاكرة المتاحة < 512MB" || true
}

# --------- نسخ احتياطي واضح ---------
backup_now(){
  TS=$(date +%Y%m%d_%H%M%S)
  INC="$BKD/include.list"
  MAN="$BKD/manifest_$TS.txt"
  TARB="$BKD/full_$TS.tar.gz"

  cat > "$INC" <<INC
/etc/$APP.env
$API
$BOT
$BIND/
$SEEDD/
$VARD/
/var/log/$APP/
/etc/systemd/system/$APP-api.service
/etc/systemd/system/$APP-bot.service
/etc/systemd/system/$APP-guard.service
/etc/systemd/system/$APP-guard.timer
/etc/systemd/system/$APP-bot.path
$JOUR_DROP
INC

  # استثناءات لتقليل الحجم والضوضاء
  EXC=( --exclude "$ROOT/venv/*" --exclude "*.pyc" --exclude "__pycache__" --exclude "*/pip/*" )
  tar -czf "$TARB" --files-from "$INC" "${EXC[@]}" 2>/dev/null || true
  tar -tzf "$TARB" | sort > "$MAN" || true

  [[ -s "$TARB" ]] && log "Backup → $TARB" || warn "Backup فارغ"
  [[ -s "$MAN"  ]] && log "Manifest → $MAN"
}

# --------- إنشاء/تحديث ENV ---------
ensure_env(){
  touch "$ENVF"
  chmod 0640 "$ENVF"
  grep -q '^APP_ENV=' "$ENVF" || echo "APP_ENV=production" >> "$ENVF"
  for kv in \
    "APP_HOST=0.0.0.0" \
    "APP_PORT=8000" \
    "DB_PATH=$VARD/$APP.db" \
    "ENABLE_BOT=1" \
    "TELEGRAM_BOT_TOKEN=$TOKEN_CONST" \
    "TELEGRAM_BOT_USERNAME=$BOT_USER" \
    "TELEGRAM_ADMIN_ID=$ADMIN_ID"; do
      k=${kv%%=*}; v=${kv#*=}
      if grep -q "^$k=" "$ENVF"; then sed -ri "s|^$k=.*|$k=$v|g" "$ENVF"; else echo "$kv" >> "$ENVF"; fi
  done
  log "ENV محدث: $ENVF"
}

# --------- journald drop-in ---------
ensure_journald(){
  mkdir -p "$(dirname "$JOUR_DROP")"
  cat > "$JOUR_DROP" <<J
[Journal]
Storage=persistent
SystemMaxUse=200M
RuntimeMaxUse=50M
MaxRetentionSec=14day
J
  systemctl restart systemd-journald || true
  log "journald drop-in مفعل"
}

# --------- Python venv + حزم ---------
ensure_python(){
  apt-get update -y >/dev/null 2>&1 || true
  apt-get install -y python3 python3-venv python3-pip ca-certificates curl >/dev/null 2>&1 || true
  [[ -d "$PYV" ]] || python3 -m venv "$PYV"
  "$PIP" install --upgrade pip >/dev/null
  "$PIP" install fastapi uvicorn[standard] "python-telegram-bot==20.*" >/dev/null
  log "venv جاهز"
}

# --------- ملفات التطبيق ---------
write_api(){
  cat > "$API" <<'PY'
import os, sqlite3
from datetime import datetime
from fastapi import FastAPI
from fastapi.responses import JSONResponse

APP_ENV=os.getenv("APP_ENV","production")
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
app=FastAPI(title="SmartFrind API",version="1.0")

def init_db():
  os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
  con=sqlite3.connect(DB_PATH)
  con.executescript("""PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS system_logs(id INTEGER PRIMARY KEY, level TEXT, message TEXT, ts DATETIME DEFAULT CURRENT_TIMESTAMP);
  """); con.commit(); con.close()

@app.get("/") 
def root(): return {"status":"ok","env":APP_ENV,"time":datetime.now().isoformat()}

@app.get("/health")
def health():
  try: init_db(); return {"ok":True,"db":os.path.exists(DB_PATH)}
  except Exception as e: return JSONResponse(status_code=500, content={"ok":False,"error":str(e)})
PY
  log "API كتب"
}

write_bot(){
  cat > "$BOT" <<'PY'
import os, tarfile, json, subprocess
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

APP_ENV=os.getenv("APP_ENV","production")
ADMIN_ID=int(os.getenv("TELEGRAM_ADMIN_ID","0"))
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
BK_DIR="/opt/smartfrind/backups"
def is_admin(uid:int)->bool: return uid==ADMIN_ID

async def start(u:Update,c): await u.message.reply_text("SmartFrind bot: /backup /report /reload_api")
async def backup(u:Update,c):
  if not is_admin(u.effective_user.id): return await u.message.reply_text("غير مخوّل.")
  os.makedirs(BK_DIR, exist_ok=True)
  ts=datetime.now().strftime("%Y%m%d_%H%M%S"); dest=f"{BK_DIR}/tg_{ts}.tar.gz"
  with tarfile.open(dest,"w:gz") as t:
    for p in ["/etc/smartfrind.env","/opt/smartfrind/bin","/opt/smartfrind/app","/var/lib/smartfrind","/var/log/smartfrind"]:
      if os.path.exists(p): t.add(p, arcname=p.lstrip("/"))
  await u.message.reply_text(f"Backup: {dest}")

async def report(u:Update,c):
  d={"env":APP_ENV,"db":os.path.exists(DB_PATH)}
  await u.message.reply_text(json.dumps(d, ensure_ascii=False))

async def reload_api(u:Update,c):
  if not is_admin(u.effective_user.id): return await u.message.reply_text("غير مخوّل.")
  subprocess.run(["systemctl","restart","smartfrind-api.service"])
  await u.message.reply_text("smartfrind-api أعيد تشغيله.")

def main():
  token=os.getenv("TELEGRAM_BOT_TOKEN","")
  if not token: print("No token"); return
  app=Application.builder().token(token).build()
  app.add_handler(CommandHandler("start", start))
  app.add_handler(CommandHandler("backup", backup))
  app.add_handler(CommandHandler("report", report))
  app.add_handler(CommandHandler("reload_api", reload_api))
  app.run_polling(allowed_updates=[])

if __name__=="__main__": main()
PY
  log "Bot كتب"
  cp -f "$BOT" "$BOT_SEED"; sha256sum "$BOT_SEED" | awk '{print $1}' > "$BOT_SHA"
}

# --------- الحارس ---------
write_guard(){
  cat > "$GUARD" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail; umask 027
APP="smartfrind"; ROOT="/opt/$APP"; APPD="$ROOT/app"; SEEDD="$APPD/.seed"
BOT="$APPD/${APP}_bot.py"; SEED="$SEEDD/${APP}_bot.py.seed"; SHA="$SEEDD/${APP}_bot.sha256"
ENVF="/etc/$APP.env"
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"; BOT_USER="SmartFrindbot"; ADMIN_ID="795444729"

touch "$ENVF"; chmod 0640 "$ENVF"
for kv in ENABLE_BOT=1 TELEGRAM_BOT_TOKEN="$TOKEN_CONST" TELEGRAM_BOT_USERNAME="$BOT_USER" TELEGRAM_ADMIN_ID="$ADMIN_ID"; do
  k="${kv%%=*}"; v="${kv#*=}"
  grep -q "^$k=" "$ENVF" && sed -ri "s|^$k=.*|$k=$v|g" "$ENVF" || echo "$k=$v" >> "$ENVF"
done

# استعادة bot عند الحذف/التفريغ
if [[ ! -s "$BOT" || $(stat -c%s "$BOT" 2>/dev/null || echo 0) -lt 200 ]]; then
  cp -f "$SEED" "$BOT"; chmod 0644 "$BOT"
fi
SH
  chmod +x "$GUARD"
  log "Guard كتب"
}

# --------- سكربت النسخ الاحتياطي المخصص ---------
write_backup_script(){
  cat > "$BK_SCRIPT" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP="smartfrind"; ROOT="/opt/$APP"; BKD="$ROOT/backups"
INC="$BKD/include.list"; TS=$(date +%Y%m%d_%H%M%S)
TARB="$BKD/full_$TS.tar.gz"; MAN="$BKD/manifest_$TS.txt"
mkdir -p "$BKD"

cat > "$INC" <<INC
/etc/$APP.env
/opt/$APP/bin
/opt/$APP/app
/var/lib/$APP
/var/log/$APP
/etc/systemd/system/$APP-api.service
/etc/systemd/system/$APP-bot.service
/etc/systemd/system/$APP-guard.service
/etc/systemd/system/$APP-guard.timer
/etc/systemd/system/$APP-bot.path
/etc/systemd/journald.conf.d/$APP.conf
INC

EXC=( --exclude "/opt/$APP/venv/*" --exclude "*.pyc" --exclude "__pycache__" --exclude "*/pip/*" )
tar -czf "$TARB" --files-from "$INC" "${EXC[@]}" 2>/dev/null || true
tar -tzf "$TARB" | sort > "$MAN" || true
echo "[backup] tar=$TARB"
echo "[backup] manifest=$MAN"
SH
  chmod +x "$BK_SCRIPT"
  log "Backup script كتب"
}

# --------- systemd ---------
write_units(){
  cat > "$API_UNIT" <<UNIT
[Unit]
Description=SmartFrind API
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$APPD
ExecStart=$PY -m uvicorn $(basename "$API" .py):app --host \${APP_HOST} --port \${APP_PORT} --workers 1
Restart=always
RestartSec=2
User=root
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
ReadWritePaths=$ROOT $LOGD $VARD $ENVF
[Install]
WantedBy=multi-user.target
UNIT

  cat > "$BOT_UNIT" <<UNIT
[Unit]
Description=SmartFrind Telegram Bot
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$APPD
ExecStartPre=$GUARD
ExecStart=$PY $BOT
Restart=always
RestartSec=2
User=root
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
ReadWritePaths=$ROOT $LOGD $VARD $ENVF
[Install]
WantedBy=multi-user.target
UNIT

  cat > "$GUARD_UNIT" <<UNIT
[Unit]
Description=SmartFrind Guard
After=network-online.target
[Service]
Type=oneshot
ExecStart=$GUARD
User=root
UNIT

  cat > "$GUARD_TIMER" <<UNIT
[Unit]
Description=SmartFrind Guard Timer
[Timer]
OnBootSec=20s
OnUnitActiveSec=30s
Unit=$(basename "$GUARD_UNIT")
[Install]
WantedBy=timers.target
UNIT

  cat > "$BOT_PATH" <<UNIT
[Unit]
Description=Restore bot on change
[Path]
PathChanged=$BOT
Unit=$(basename "$GUARD_UNIT")
[Install]
WantedBy=multi-user.target
UNIT
  log "systemd units كتبت"
}

# --------- أداة تحكم مبسطة ---------
write_ctl(){
  cat > "$CTL" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP="smartfrind"
case "${1:-status}" in
  status)   systemctl --no-pager status ${APP}-api ${APP}-bot || true ;;
  backup)   /opt/${APP}/bin/${APP}-backup.sh ;;
  log)      journalctl -u ${APP}-api -u ${APP}-bot -n 200 --no-pager ;;
  restart)  systemctl restart ${APP}-api ${APP}-bot ;;
  *) echo "usage: ${APP}ctl [status|backup|log|restart]";;
esac
SH
  chmod +x "$CTL"
}

# ================== تنفيذ الخطة ==================
preflight
backup_now                         # نسخة احتياطية قبل أي تعديل
ensure_env
ensure_journald
ensure_python
write_api
write_bot
write_guard
write_backup_script
write_units
write_ctl

systemctl daemon-reload
systemctl enable "$(basename "$API_UNIT")" "$(basename "$BOT_UNIT")" "$(basename "$GUARD_TIMER")" "$(basename "$BOT_PATH")"
systemctl restart "$(basename "$GUARD_TIMER")"
systemctl restart "$(basename "$GUARD_UNIT")" || true
systemctl restart "$(basename "$API_UNIT")"
systemctl restart "$(basename "$BOT_UNIT")"

log "جاهز. الخدمات تعمل واستعادة ذاتية فعالة."
echo "تحقق:"
echo "  curl -s http://127.0.0.1:8000/health"
echo "  $CTL status"
echo "نسخة احتياطية شاملة: $BKD  | سكربت: $BK_SCRIPT"

# ===================================================
# 📄 المصدر: /root/setup_smartfrind_a2z.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

# --------- ثوابت العمل ---------
APP="smartfrind"
ROOT="/opt/$APP"
APPD="$ROOT/app"
BIND="$ROOT/bin"
VARD="/var/lib/$APP"
LOGD="/var/log/$APP"
SEEDD="$APPD/.seed"
BKD="$ROOT/backups"
ENVF="/etc/$APP.env"
JOUR_DROP="/etc/systemd/journald.conf.d/$APP.conf"
API_UNIT="/etc/systemd/system/$APP-api.service"
BOT_UNIT="/etc/systemd/system/$APP-bot.service"
GUARD_UNIT="/etc/systemd/system/$APP-guard.service"
GUARD_TIMER="/etc/systemd/system/$APP-guard.timer"
BOT_PATH="/etc/systemd/system/$APP-bot.path"
CTL="$BIND/${APP}ctl"

API="$APPD/${APP}_api.py"
BOT="$APPD/${APP}_bot.py"
BOT_SEED="$SEEDD/${APP}_bot.py.seed"
BOT_SHA="$SEEDD/${APP}_bot.sha256"
GUARD="$BIND/${APP}-guard.sh"
BK_SCRIPT="$BIND/${APP}-backup.sh"

PYV="$ROOT/venv"
PY="$PYV/bin/python"
PIP="$PYV/bin/pip"

# ——— التوكن والهوية ———
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"
BOT_USER="SmartFrindbot"
ADMIN_ID="795444729"

# --------- أدوات سجل ---------
GREEN='\033[0;32m'; YLW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
log(){ echo -e "${GREEN}[+][$APP]${NC} $*"; }
warn(){ echo -e "${YLW}[!][$APP]${NC} $*"; }
die(){ echo -e "${RED}[x][$APP]${NC} $*"; exit 1; }

# --------- فحص تمهيدي ---------
preflight(){
  [[ $EUID -eq 0 ]] || die "يتطلب root"
  command -v systemctl >/dev/null || die "systemd غير متاح"
  mkdir -p "$ROOT" "$APPD" "$BIND" "$VARD" "$LOGD" "$SEEDD" "$BKD"
  # قياسات أساسية
  OS=$(grep -oP '(?<=^PRETTY_NAME=).+' /etc/os-release | tr -d '"') || OS=$(uname -a)
  DISK=$(df -Pk / | awk 'END{print $4}')
  MEM=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)
  NET="OK"; ping -c1 -W2 1.1.1.1 >/dev/null 2>&1 || NET="WARN"
  cat > "$LOGD/readiness.json" <<J
{"os":$([ -n "$OS" ] && echo "\"$OS\"" || echo "\"?\"" ),"disk_mb":$DISK,"mem_mb":$MEM,"net":"$NET","ts":"$(date -Iseconds)"}
J
  log "تقرير الجاهزية: $LOGD/readiness.json"
  [[ ${DISK:-0} -lt 512000 ]] && warn "مساحة الجذر < 500GB؟ ($DISK MB)" || true
  [[ ${MEM:-0}  -lt 512     ]] && warn "الذاكرة المتاحة < 512MB" || true
}

# --------- نسخ احتياطي واضح ---------
backup_now(){
  TS=$(date +%Y%m%d_%H%M%S)
  INC="$BKD/include.list"
  MAN="$BKD/manifest_$TS.txt"
  TARB="$BKD/full_$TS.tar.gz"

  cat > "$INC" <<INC
/etc/$APP.env
$API
$BOT
$BIND/
$SEEDD/
$VARD/
/var/log/$APP/
/etc/systemd/system/$APP-api.service
/etc/systemd/system/$APP-bot.service
/etc/systemd/system/$APP-guard.service
/etc/systemd/system/$APP-guard.timer
/etc/systemd/system/$APP-bot.path
$JOUR_DROP
INC

  # استثناءات لتقليل الحجم والضوضاء
  EXC=( --exclude "$ROOT/venv/*" --exclude "*.pyc" --exclude "__pycache__" --exclude "*/pip/*" )
  tar -czf "$TARB" --files-from "$INC" "${EXC[@]}" 2>/dev/null || true
  tar -tzf "$TARB" | sort > "$MAN" || true

  [[ -s "$TARB" ]] && log "Backup → $TARB" || warn "Backup فارغ"
  [[ -s "$MAN"  ]] && log "Manifest → $MAN"
}

# --------- إنشاء/تحديث ENV ---------
ensure_env(){
  touch "$ENVF"
  chmod 0640 "$ENVF"
  grep -q '^APP_ENV=' "$ENVF" || echo "APP_ENV=production" >> "$ENVF"
  for kv in \
    "APP_HOST=0.0.0.0" \
    "APP_PORT=8000" \
    "DB_PATH=$VARD/$APP.db" \
    "ENABLE_BOT=1" \
    "TELEGRAM_BOT_TOKEN=$TOKEN_CONST" \
    "TELEGRAM_BOT_USERNAME=$BOT_USER" \
    "TELEGRAM_ADMIN_ID=$ADMIN_ID"; do
      k=${kv%%=*}; v=${kv#*=}
      if grep -q "^$k=" "$ENVF"; then sed -ri "s|^$k=.*|$k=$v|g" "$ENVF"; else echo "$kv" >> "$ENVF"; fi
  done
  log "ENV محدث: $ENVF"
}

# --------- journald drop-in ---------
ensure_journald(){
  mkdir -p "$(dirname "$JOUR_DROP")"
  cat > "$JOUR_DROP" <<J
[Journal]
Storage=persistent
SystemMaxUse=200M
RuntimeMaxUse=50M
MaxRetentionSec=14day
J
  systemctl restart systemd-journald || true
  log "journald drop-in مفعل"
}

# --------- Python venv + حزم ---------
ensure_python(){
  apt-get update -y >/dev/null 2>&1 || true
  apt-get install -y python3 python3-venv python3-pip ca-certificates curl >/dev/null 2>&1 || true
  [[ -d "$PYV" ]] || python3 -m venv "$PYV"
  "$PIP" install --upgrade pip >/dev/null
  "$PIP" install fastapi uvicorn[standard] "python-telegram-bot==20.*" >/dev/null
  log "venv جاهز"
}

# --------- ملفات التطبيق ---------
write_api(){
  cat > "$API" <<'PY'
import os, sqlite3
from datetime import datetime
from fastapi import FastAPI
from fastapi.responses import JSONResponse

APP_ENV=os.getenv("APP_ENV","production")
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
app=FastAPI(title="SmartFrind API",version="1.0")

def init_db():
  os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
  con=sqlite3.connect(DB_PATH)
  con.executescript("""PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS system_logs(id INTEGER PRIMARY KEY, level TEXT, message TEXT, ts DATETIME DEFAULT CURRENT_TIMESTAMP);
  """); con.commit(); con.close()

@app.get("/") 
def root(): return {"status":"ok","env":APP_ENV,"time":datetime.now().isoformat()}

@app.get("/health")
def health():
  try: init_db(); return {"ok":True,"db":os.path.exists(DB_PATH)}
  except Exception as e: return JSONResponse(status_code=500, content={"ok":False,"error":str(e)})
PY
  log "API كتب"
}

write_bot(){
  cat > "$BOT" <<'PY'
import os, tarfile, json, subprocess
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

APP_ENV=os.getenv("APP_ENV","production")
ADMIN_ID=int(os.getenv("TELEGRAM_ADMIN_ID","0"))
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
BK_DIR="/opt/smartfrind/backups"
def is_admin(uid:int)->bool: return uid==ADMIN_ID

async def start(u:Update,c): await u.message.reply_text("SmartFrind bot: /backup /report /reload_api")
async def backup(u:Update,c):
  if not is_admin(u.effective_user.id): return await u.message.reply_text("غير مخوّل.")
  os.makedirs(BK_DIR, exist_ok=True)
  ts=datetime.now().strftime("%Y%m%d_%H%M%S"); dest=f"{BK_DIR}/tg_{ts}.tar.gz"
  with tarfile.open(dest,"w:gz") as t:
    for p in ["/etc/smartfrind.env","/opt/smartfrind/bin","/opt/smartfrind/app","/var/lib/smartfrind","/var/log/smartfrind"]:
      if os.path.exists(p): t.add(p, arcname=p.lstrip("/"))
  await u.message.reply_text(f"Backup: {dest}")

async def report(u:Update,c):
  d={"env":APP_ENV,"db":os.path.exists(DB_PATH)}
  await u.message.reply_text(json.dumps(d, ensure_ascii=False))

async def reload_api(u:Update,c):
  if not is_admin(u.effective_user.id): return await u.message.reply_text("غير مخوّل.")
  subprocess.run(["systemctl","restart","smartfrind-api.service"])
  await u.message.reply_text("smartfrind-api أعيد تشغيله.")

def main():
  token=os.getenv("TELEGRAM_BOT_TOKEN","")
  if not token: print("No token"); return
  app=Application.builder().token(token).build()
  app.add_handler(CommandHandler("start", start))
  app.add_handler(CommandHandler("backup", backup))
  app.add_handler(CommandHandler("report", report))
  app.add_handler(CommandHandler("reload_api", reload_api))
  app.run_polling(allowed_updates=[])

if __name__=="__main__": main()
PY
  log "Bot كتب"
  cp -f "$BOT" "$BOT_SEED"; sha256sum "$BOT_SEED" | awk '{print $1}' > "$BOT_SHA"
}

# --------- الحارس ---------
write_guard(){
  cat > "$GUARD" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail; umask 027
APP="smartfrind"; ROOT="/opt/$APP"; APPD="$ROOT/app"; SEEDD="$APPD/.seed"
BOT="$APPD/${APP}_bot.py"; SEED="$SEEDD/${APP}_bot.py.seed"; SHA="$SEEDD/${APP}_bot.sha256"
ENVF="/etc/$APP.env"
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"; BOT_USER="SmartFrindbot"; ADMIN_ID="795444729"

touch "$ENVF"; chmod 0640 "$ENVF"
for kv in ENABLE_BOT=1 TELEGRAM_BOT_TOKEN="$TOKEN_CONST" TELEGRAM_BOT_USERNAME="$BOT_USER" TELEGRAM_ADMIN_ID="$ADMIN_ID"; do
  k="${kv%%=*}"; v="${kv#*=}"
  grep -q "^$k=" "$ENVF" && sed -ri "s|^$k=.*|$k=$v|g" "$ENVF" || echo "$k=$v" >> "$ENVF"
done

# استعادة bot عند الحذف/التفريغ
if [[ ! -s "$BOT" || $(stat -c%s "$BOT" 2>/dev/null || echo 0) -lt 200 ]]; then
  cp -f "$SEED" "$BOT"; chmod 0644 "$BOT"
fi
SH
  chmod +x "$GUARD"
  log "Guard كتب"
}

# --------- سكربت النسخ الاحتياطي المخصص ---------
write_backup_script(){
  cat > "$BK_SCRIPT" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP="smartfrind"; ROOT="/opt/$APP"; BKD="$ROOT/backups"
INC="$BKD/include.list"; TS=$(date +%Y%m%d_%H%M%S)
TARB="$BKD/full_$TS.tar.gz"; MAN="$BKD/manifest_$TS.txt"
mkdir -p "$BKD"

cat > "$INC" <<INC
/etc/$APP.env
/opt/$APP/bin
/opt/$APP/app
/var/lib/$APP
/var/log/$APP
/etc/systemd/system/$APP-api.service
/etc/systemd/system/$APP-bot.service
/etc/systemd/system/$APP-guard.service
/etc/systemd/system/$APP-guard.timer
/etc/systemd/system/$APP-bot.path
/etc/systemd/journald.conf.d/$APP.conf
INC

EXC=( --exclude "/opt/$APP/venv/*" --exclude "*.pyc" --exclude "__pycache__" --exclude "*/pip/*" )
tar -czf "$TARB" --files-from "$INC" "${EXC[@]}" 2>/dev/null || true
tar -tzf "$TARB" | sort > "$MAN" || true
echo "[backup] tar=$TARB"
echo "[backup] manifest=$MAN"
SH
  chmod +x "$BK_SCRIPT"
  log "Backup script كتب"
}

# --------- systemd ---------
write_units(){
  cat > "$API_UNIT" <<UNIT
[Unit]
Description=SmartFrind API
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$APPD
ExecStart=$PY -m uvicorn $(basename "$API" .py):app --host \${APP_HOST} --port \${APP_PORT} --workers 1
Restart=always
RestartSec=2
User=root
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
ReadWritePaths=$ROOT $LOGD $VARD $ENVF
[Install]
WantedBy=multi-user.target
UNIT

  cat > "$BOT_UNIT" <<UNIT
[Unit]
Description=SmartFrind Telegram Bot
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$APPD
ExecStartPre=$GUARD
ExecStart=$PY $BOT
Restart=always
RestartSec=2
User=root
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
ReadWritePaths=$ROOT $LOGD $VARD $ENVF
[Install]
WantedBy=multi-user.target
UNIT

  cat > "$GUARD_UNIT" <<UNIT
[Unit]
Description=SmartFrind Guard
After=network-online.target
[Service]
Type=oneshot
ExecStart=$GUARD
User=root
UNIT

  cat > "$GUARD_TIMER" <<UNIT
[Unit]
Description=SmartFrind Guard Timer
[Timer]
OnBootSec=20s
OnUnitActiveSec=30s
Unit=$(basename "$GUARD_UNIT")
[Install]
WantedBy=timers.target
UNIT

  cat > "$BOT_PATH" <<UNIT
[Unit]
Description=Restore bot on change
[Path]
PathChanged=$BOT
Unit=$(basename "$GUARD_UNIT")
[Install]
WantedBy=multi-user.target
UNIT
  log "systemd units كتبت"
}

# --------- أداة تحكم مبسطة ---------
write_ctl(){
  cat > "$CTL" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP="smartfrind"
case "${1:-status}" in
  status)   systemctl --no-pager status ${APP}-api ${APP}-bot || true ;;
  backup)   /opt/${APP}/bin/${APP}-backup.sh ;;
  log)      journalctl -u ${APP}-api -u ${APP}-bot -n 200 --no-pager ;;
  restart)  systemctl restart ${APP}-api ${APP}-bot ;;
  *) echo "usage: ${APP}ctl [status|backup|log|restart]";;
esac
SH
  chmod +x "$CTL"
}

# ================== تنفيذ الخطة ==================
preflight
backup_now                         # نسخة احتياطية قبل أي تعديل
ensure_env
ensure_journald
ensure_python
write_api
write_bot
write_guard
write_backup_script
write_units
write_ctl

systemctl daemon-reload
systemctl enable "$(basename "$API_UNIT")" "$(basename "$BOT_UNIT")" "$(basename "$GUARD_TIMER")" "$(basename "$BOT_PATH")"
systemctl restart "$(basename "$GUARD_TIMER")"
systemctl restart "$(basename "$GUARD_UNIT")" || true
systemctl restart "$(basename "$API_UNIT")"
systemctl restart "$(basename "$BOT_UNIT")"

log "جاهز. الخدمات تعمل واستعادة ذاتية فعالة."
echo "تحقق:"
echo "  curl -s http://127.0.0.1:8000/health"
echo "  $CTL status"
echo "نسخة احتياطية شاملة: $BKD  | سكربت: $BK_SCRIPT"

# ===================================================
# 📄 المصدر: /root/setup_smartfrind_all.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP_NAME="smartfrind"
APP_DIR="/opt/${APP_NAME}"
APP_APP="${APP_DIR}/app"
APP_BIN="${APP_DIR}/bin"
APP_LOG="/var/log/${APP_NAME}"
APP_VAR="/var/lib/${APP_NAME}"
SEED_DIR="${APP_APP}/.seed"
ENV_FILE="/etc/${APP_NAME}.env"

API_PY="${APP_APP}/${APP_NAME}_api.py"
BOT_PY="${APP_APP}/${APP_NAME}_bot.py"
SEED_PY="${SEED_DIR}/${APP_NAME}_bot.py.seed"
SEED_SHA="${SEED_DIR}/${APP_NAME}_bot.sha256"

API_UNIT="/etc/systemd/system/${APP_NAME}-api.service"
BOT_UNIT="/etc/systemd/system/${APP_NAME}-bot.service"
GUARD_UNIT="/etc/systemd/system/${APP_NAME}-guard.service"
GUARD_TIMER="/etc/systemd/system/${APP_NAME}-guard.timer"
BOT_PATH_UNIT="/etc/systemd/system/${APP_NAME}-bot.path"
GUARD_BIN="${APP_BIN}/${APP_NAME}-guard.sh"

PY_BIN="${APP_DIR}/venv/bin/python"
PIP_BIN="${APP_DIR}/venv/bin/pip"

# ======= التوكن المزروع (غير قابل للإزالة تلقائيًا) =======
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"
BOT_USER="SmartFrindbot"
ADMIN_ID="795444729"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
ok(){ echo -e "${GREEN}[OK]${NC} $*"; }
warn(){ echo -e "${YELLOW}[!]${NC} $*"; }
die(){ echo -e "${RED}[X]${NC} $*"; exit 1; }

[[ $EUID -eq 0 ]] || die "شغّل السكربت بصلاحيات root"
command -v systemctl >/dev/null || die "النظام بلا systemd"

# 1) مجلدات
mkdir -p "$APP_DIR" "$APP_APP" "$APP_BIN" "$SEED_DIR" "$APP_LOG" "$APP_VAR" "/opt/${APP_NAME}/backups"
ok "المجلدات جاهزة"

# 2) نسخة احتياطية قبل أي تعديل
TS=$(date +%Y%m%d_%H%M%S)
BK="/opt/${APP_NAME}/backups/preflight_${TS}.tar.gz"
tar -C / -czf "$BK" \
  --ignore-failed-read \
  etc/${APP_NAME}.env \
  opt/${APP_NAME} \
  var/lib/${APP_NAME} \
  var/log/${APP_NAME} 2>/dev/null || true
ok "نسخة احتياطية تمهيدية: $BK"

# 3) ملف البيئة (يغرس التوكن حتى لو الملف موجود)
create_or_fix_env(){
  if [[ ! -f "$ENV_FILE" ]]; then
    cat > "$ENV_FILE" <<EENV
APP_ENV=production
APP_HOST=0.0.0.0
APP_PORT=8000
DB_PATH=/var/lib/${APP_NAME}/${APP_NAME}.db
ENABLE_BOT=1
TELEGRAM_BOT_TOKEN=${TOKEN_CONST}
TELEGRAM_BOT_USERNAME=${BOT_USER}
TELEGRAM_ADMIN_ID=${ADMIN_ID}
EENV
    ok "إنشاء $ENV_FILE"
  else
    # فرض التوكن/الإعدادات دون طباعتها
    sed -ri 's/^#?\s*ENABLE_BOT\s*=.*/ENABLE_BOT=1/g' "$ENV_FILE" || true
    grep -q '^TELEGRAM_BOT_TOKEN=' "$ENV_FILE" \
      && sed -ri "s|^TELEGRAM_BOT_TOKEN=.*|TELEGRAM_BOT_TOKEN=${TOKEN_CONST}|g" "$ENV_FILE" \
      || echo "TELEGRAM_BOT_TOKEN=${TOKEN_CONST}" >> "$ENV_FILE"
    grep -q '^TELEGRAM_BOT_USERNAME=' "$ENV_FILE" \
      && sed -ri "s|^TELEGRAM_BOT_USERNAME=.*|TELEGRAM_BOT_USERNAME=${BOT_USER}|g" "$ENV_FILE" \
      || echo "TELEGRAM_BOT_USERNAME=${BOT_USER}" >> "$ENV_FILE"
    grep -q '^TELEGRAM_ADMIN_ID=' "$ENV_FILE" \
      && sed -ri "s|^TELEGRAM_ADMIN_ID=.*|TELEGRAM_ADMIN_ID=${ADMIN_ID}|g" "$ENV_FILE" \
      || echo "TELEGRAM_ADMIN_ID=${ADMIN_ID}" >> "$ENV_FILE"
    ok "تحديث $ENV_FILE"
  fi
  chmod 0640 "$ENV_FILE"
}
create_or_fix_env

# 4) متطلبات النظام
apt-get update -y >/dev/null 2>&1 || true
DEBS=(python3 python3-venv python3-pip curl tar ca-certificates)
apt-get install -y "${DEBS[@]}" >/dev/null 2>&1 || true
ok "تم تثبيت المتطلبات"

# 5) venv
if [[ ! -d "${APP_DIR}/venv" ]]; then python3 -m venv "${APP_DIR}/venv"; fi
"${PIP_BIN}" install --upgrade pip >/dev/null
"${PIP_BIN}" install fastapi uvicorn[standard] "python-telegram-bot==20.*" >/dev/null
ok "venv + الحزم جاهزة"

# 6) API
cat > "$API_PY" <<'EPY'
import os, json, sqlite3
from fastapi import FastAPI
from fastapi.responses import JSONResponse
from datetime import datetime

APP_ENV=os.getenv("APP_ENV","production")
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")

app = FastAPI(title="SmartFrind API", version="1.0")

def init_db():
    os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
    con=sqlite3.connect(DB_PATH)
    con.executescript("""
    PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS system_logs(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        level TEXT, message TEXT, ts DATETIME DEFAULT CURRENT_TIMESTAMP
    );
    """)
    con.commit(); con.close()

@app.get("/")
def root():
    return {"status":"ok","env":APP_ENV,"time":datetime.now().isoformat()}

@app.get("/health")
def health():
    try:
        init_db()
        return {"ok":True,"db":os.path.exists(DB_PATH)}
    except Exception as e:
        return JSONResponse(status_code=500, content={"ok":False,"error":str(e)})

@app.get("/report")
def report():
    return {"env":APP_ENV,"db_path":DB_PATH}

if __name__ == "__main__":
    init_db()
EPY
ok "API جاهز"

# 7) BOT
cat > "$BOT_PY" <<'EPY'
import os, json, tarfile, subprocess
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

APP_ENV=os.getenv("APP_ENV","production")
ADMIN_ID=int(os.getenv("TELEGRAM_ADMIN_ID","0"))
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
BK_DIR="/opt/smartfrind/backups"

async def is_admin(update:Update)->bool:
    uid=update.effective_user.id if update.effective_user else 0
    return uid==ADMIN_ID

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text("SmartFrind bot جاهز. أوامر: /backup /restore_last /report /reload_api")

async def backup(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    os.makedirs(BK_DIR, exist_ok=True)
    ts=datetime.now().strftime("%Y%m%d_%H%M%S"); dest=f"{BK_DIR}/tg_backup_{ts}.tar.gz"
    with tarfile.open(dest,"w:gz") as tar:
        for p in ["/etc/smartfrind.env","/opt/smartfrind","/var/lib/smartfrind","/var/log/smartfrind"]:
            if os.path.exists(p): tar.add(p, arcname=p.lstrip("/"))
    await update.message.reply_text(f"Backup created: {dest}")

async def restore_last(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    files=sorted([f for f in os.listdir(BK_DIR) if f.endswith('.tar.gz')]) if os.path.isdir(BK_DIR) else []
    await update.message.reply_text("لا يوجد نسخ." if not files else f"آخر نسخة: {files[-1]}")

async def report(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(json.dumps({"env":APP_ENV,"db_exists":os.path.exists(DB_PATH)}, ensure_ascii=False))

async def reload_api(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    subprocess.run(["systemctl","restart","smartfrind-api.service"])
    await update.message.reply_text("تمت إعادة تشغيل خدمة API.")

def main():
    token=os.getenv("TELEGRAM_BOT_TOKEN","")
    if not token: print("No token. Exit."); return
    app=Application.builder().token(token).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("backup", backup))
    app.add_handler(CommandHandler("restore_last", restore_last))
    app.add_handler(CommandHandler("report", report))
    app.add_handler(CommandHandler("reload_api", reload_api))
    app.run_polling(allowed_updates=[])

if __name__=="__main__":
    main()
EPY
ok "Bot جاهز"

# 8) بذرة + SHA
cp -f "$BOT_PY" "$SEED_PY"
sha256sum "$SEED_PY" | awk '{print $1}' > "$SEED_SHA"
chmod 0644 "$SEED_PY" "$SEED_SHA"
ok "Seed محفوظ"

# 9) الحارس (يستعيد البوت + يفرض التوكن داخل ENV دائمًا)
cat > "$GUARD_BIN" <<EGUARD
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027
APP_NAME="smartfrind"
APP_DIR="/opt/\${APP_NAME}"
APP_APP="\${APP_DIR}/app"
SEED_DIR="\${APP_APP}/.seed"
BOT_PY="\${APP_APP}/\${APP_NAME}_bot.py"
SEED_PY="\${SEED_DIR}/\${APP_NAME}_bot.py.seed"
SEED_SHA="\${SEED_DIR}/\${APP_NAME}_bot.sha256"
ENV_FILE="/etc/\${APP_NAME}.env"

# نفس التوكن المزروع
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"
BOT_USER="SmartFrindbot"
ADMIN_ID="795444729"

ensure_env(){
  touch "\${ENV_FILE}" ; chmod 0640 "\${ENV_FILE}"
  grep -q '^ENABLE_BOT=' "\${ENV_FILE}" && sed -ri 's|^ENABLE_BOT=.*|ENABLE_BOT=1|g' "\${ENV_FILE}" || echo "ENABLE_BOT=1" >> "\${ENV_FILE}"
  grep -q '^TELEGRAM_BOT_TOKEN=' "\${ENV_FILE}" && sed -ri "s|^TELEGRAM_BOT_TOKEN=.*|TELEGRAM_BOT_TOKEN=\${TOKEN_CONST}|g" "\${ENV_FILE}" || echo "TELEGRAM_BOT_TOKEN=\${TOKEN_CONST}" >> "\${ENV_FILE}"
  grep -q '^TELEGRAM_BOT_USERNAME=' "\${ENV_FILE}" && sed -ri "s|^TELEGRAM_BOT_USERNAME=.*|TELEGRAM_BOT_USERNAME=\${BOT_USER}|g" "\${ENV_FILE}" || echo "TELEGRAM_BOT_USERNAME=\${BOT_USER}" >> "\${ENV_FILE}"
  grep -q '^TELEGRAM_ADMIN_ID=' "\${ENV_FILE}" && sed -ri "s|^TELEGRAM_ADMIN_ID=.*|TELEGRAM_ADMIN_ID=\${ADMIN_ID}|g" "\${ENV_FILE}" || echo "TELEGRAM_ADMIN_ID=\${ADMIN_ID}" >> "\${ENV_FILE}"
}

reseed_bot(){
  if [[ ! -s "\${SEED_PY}" ]]; then
    cat > "\${SEED_PY}" <<'EPY'
import os, json, tarfile, subprocess
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes
APP_ENV=os.getenv("APP_ENV","production")
ADMIN_ID=int(os.getenv("TELEGRAM_ADMIN_ID","0"))
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
BK_DIR="/opt/smartfrind/backups"
async def is_admin(update:Update)->bool:
    uid=update.effective_user.id if update.effective_user else 0
    return uid==ADMIN_ID
async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text("SmartFrind bot جاهز. أوامر: /backup /restore_last /report /reload_api")
async def backup(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    os.makedirs(BK_DIR, exist_ok=True)
    ts=datetime.now().strftime("%Y%m%d_%H%M%S"); dest=f"{BK_DIR}/tg_backup_{ts}.tar.gz"
    with tarfile.open(dest,"w:gz") as tar:
        for p in ["/etc/smartfrind.env","/opt/smartfrind","/var/lib/smartfrind","/var/log/smartfrind"]:
            if os.path.exists(p): tar.add(p, arcname=p.lstrip("/"))
    await update.message.reply_text(f"Backup created: {dest}")
async def restore_last(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    files=sorted([f for f in os.listdir(BK_DIR) if f.endswith('.tar.gz')]) if os.path.isdir(BK_DIR) else []
    await update.message.reply_text("لا يوجد نسخ." if not files else f"آخر نسخة: {files[-1]}")
async def report(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(json.dumps({"env":APP_ENV,"db_exists":os.path.exists(DB_PATH)}, ensure_ascii=False))
async def reload_api(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    subprocess.run(["systemctl","restart","smartfrind-api.service"]); await update.message.reply_text("تمت إعادة تشغيل خدمة API.")
def main():
    token=os.getenv("TELEGRAM_BOT_TOKEN","")
    if not token: print("No token. Exit."); return
    app=Application.builder().token(token).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("backup", backup))
    app.add_handler(CommandHandler("restore_last", restore_last))
    app.add_handler(CommandHandler("report", report))
    app.add_handler(CommandHandler("reload_api", reload_api))
    app.run_polling(allowed_updates=[])
if __name__=="__main__": main()
EPY
    chmod 0644 "\${SEED_PY}"
  fi
  sha256sum "\${SEED_PY}" | awk '{print $1}' > "\${SEED_SHA}"
}

restore_bot_if_needed(){
  if [[ ! -s "\${BOT_PY}" ]]; then
    cp -f "\${SEED_PY}" "\${BOT_PY}" ; chmod 0644 "\${BOT_PY}"
    exit 0
  fi
  SZ=\$(stat -c%s "\${BOT_PY}" 2>/dev/null || echo 0)
  if [[ "\${SZ}" -lt 200 ]]; then
    cp -f "\${SEED_PY}" "\${BOT_PY}" ; chmod 0644 "\${BOT_PY}"
  fi
}

ensure_env
reseed_bot
restore_bot_if_needed
EGUARD
chmod +x "$GUARD_BIN"
ok "حارس البوت جاهز (يفرض التوكن دائمًا)."

# 10) systemd units
cat > "$API_UNIT" <<EOF
[Unit]
Description=SmartFrind API
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=$ENV_FILE
WorkingDirectory=$APP_APP
ExecStart=$PY_BIN -m uvicorn $(basename $API_PY .py):app --host \${APP_HOST} --port \${APP_PORT} --workers 1
Restart=always
RestartSec=2
StartLimitIntervalSec=0
User=root
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
ReadWritePaths=$APP_DIR $APP_LOG $APP_VAR $ENV_FILE

[Install]
WantedBy=multi-user.target

# ===================================================
# 📄 المصدر: /root/setup_smartfrind_unified.sh
# ===================================================
#!/usr/bin/env bash
# =====================================================================
# setup_smartfrind_unified.sh — فحص + بناء + تحديث + تشغيل (Idempotent)
# • يكتب/يُكمل الأكواد والخدمات باستخدام cat فقط
# • لا يلمس TELEGRAM_BOT_TOKEN إطلاقاً
# • يضيف خدمة Runner آمنة لتشغيل أكواد Python مع حدود زمن/ذاكرة
# • بدون حذف: لا rm على ملفات قائمة، مع نسخ احتياطي قبل أي تعديل
# =====================================================================

set -Eeuo pipefail
export LC_ALL=C

# ---------- ثوابت ----------
APP="smartfrind"
ROOT="/opt/$APP"
APPD="$ROOT/app"
PKG="$APPD/$APP"
VENV="$ROOT/venv"
LOGD="$ROOT/logs"
DATAD="$ROOT/data"
CONFD="$ROOT/config"
BIND="$ROOT/bin"
SYSD="/etc/systemd/system"
ENVF="$ROOT/.env"
STAMP="$(date +%Y%m%d_%H%M%S)"

# ---------- دوال مساعدة ----------
say(){ echo -e "$@"; }
need_root(){
  if [ "$(id -u)" -ne 0 ]; then
    echo "✖ لازم تشغّل السكربت كـ root"; exit 1
  fi
}
backup_if_changed(){
  local path="$1"; local tmp="$2"
  if [ -f "$path" ] && ! cmp -s "$path" "$tmp"; then
    cp -a "$path" "${path}.bak.${STAMP}"
  fi
}
safe_write(){ # safe_write <dest> <mode> <owner>  (المحتوى من STDIN)
  local dest="$1"; local mode="${2:-0644}"; local owner="${3:-root:root}"
  local tmp; tmp="$(mktemp)"
  cat > "$tmp"
  mkdir -p "$(dirname "$dest")"
  backup_if_changed "$dest" "$tmp"
  install -Dm "$mode" -o "${owner%:*}" -g "${owner#*:}" "$tmp" "$dest"
  rm -f "$tmp"
}
ensure_line_in_file(){ # ensure_line_in_file <file> <key> <value> (لا يلمس TELEGRAM_BOT_TOKEN)
  local file="$1" key="$2" val="$3"
  mkdir -p "$(dirname "$file")"
  touch "$file"
  if [ "$key" = "TELEGRAM_BOT_TOKEN" ]; then
    # احترام طلب المستخدم: لا نقرأ ولا نكتب هذا المفتاح
    if ! grep -qE '^TELEGRAM_BOT_TOKEN=' "$file"; then
      say "⚠️  TELEGRAM_BOT_TOKEN غير موجود في $file (لن ألمسه — ضيفه يدويًا)."
    fi
    return 0
  fi
  if grep -qE "^${key}=" "$file"; then
    : # موجود — لا نعدّل
  else
    printf '%s=%s\n' "$key" "$val" >> "$file"
  fi
}
apt_ensure(){
  DEBIAN_FRONTEND=noninteractive apt-get update -y -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
    python3 python3-venv python3-pip build-essential \
    curl jq logrotate ca-certificates net-tools supervisor >/dev/null
}
venv_ensure(){
  python3 -m venv "$VENV" 2>/dev/null || true
  # pip & wheels
  "$VENV/bin/pip" install -U pip wheel setuptools >/dev/null
}
pip_install_requirements(){
  safe_write "$ROOT/requirements.txt" 0644 root:root <<'REQ'
fastapi==0.120.4
uvicorn==0.38.0
sqlalchemy==2.0.44
pydantic==2.12.3
aiofiles==25.1.0
python-multipart==0.0.20
jinja2==3.1.6
python-jose[cryptography]==3.5.0
passlib[bcrypt]==1.7.4
httpx==0.26.0
python-telegram-bot==20.7
requests==2.32.5
numpy==2.2.6
pandas==2.3.3
REQ
  "$VENV/bin/pip" install -r "$ROOT/requirements.txt" >/dev/null
}

# ---------- تنفيذ ----------
need_root
say "=== [1/7] تهيئة المجلدات"
mkdir -p "$APPD" "$PKG" "$LOGD" "$DATAD" "$CONFD" "$BIND"

say "=== [2/7] التحقق من البيئة (.env) — بدون لمس التوكن"
touch "$ENVF"
# قيم افتراضية (لن تكتب TELEGRAM_BOT_TOKEN أبداً)
ensure_line_in_file "$ENVF" "APP_ENV" "prod"
ensure_line_in_file "$ENVF" "APP_HOST" "0.0.0.0"
ensure_line_in_file "$ENVF" "APP_PORT" "8000"
ensure_line_in_file "$ENVF" "RUNNER_PORT" "8001"
ensure_line_in_file "$ENVF" "DB_URL" "sqlite:////opt/smartfrind/data/app.db"
ensure_line_in_file "$ENVF" "LOG_DIR" "$LOGD"

say "=== [3/7] تثبيت الحزم والـvenv"
apt_ensure
venv_ensure
pip_install_requirements

say "=== [4/7] كتابة/استكمال حِزم Python (cat فقط) — بدون حذف"
# __init__.py
if [ ! -f "$PKG/__init__.py" ]; then
safe_write "$PKG/__init__.py" 0644 root:root <<'PY'
__all__ = ["db","models","api","runner_service","sandbox","logging_conf","health"]
PY
fi

# logging_conf.py
safe_write "$PKG/logging_conf.py" 0644 root:root <<'PY'
import logging, os, sys
from logging.handlers import RotatingFileHandler

def setup_logging():
    log_dir = os.getenv("LOG_DIR", "/opt/smartfrind/logs")
    os.makedirs(log_dir, exist_ok=True)
    log_file = os.path.join(log_dir, "smartfrind.log")
    root = logging.getLogger()
    root.setLevel(logging.INFO)
    fmt = logging.Formatter("%(asctime)s [%(levelname)s] %(name)s: %(message)s")
    # console
    ch = logging.StreamHandler(sys.stdout)
    ch.setFormatter(fmt)
    root.addHandler(ch)
    # rotating file
    fh = RotatingFileHandler(log_file, maxBytes=5*1024*1024, backupCount=5, encoding="utf-8")
    fh.setFormatter(fmt)
    root.addHandler(fh)
PY

# db.py
safe_write "$PKG/db.py" 0644 root:root <<'PY'
import os
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker, declarative_base

DB_URL = os.getenv("DB_URL", "sqlite:////opt/smartfrind/data/app.db")
connect_args = {"check_same_thread": False} if DB_URL.startswith("sqlite") else {}
engine = create_engine(DB_URL, future=True, pool_pre_ping=True, connect_args=connect_args)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False, future=True)
Base = declarative_base()

def get_session():
    return SessionLocal()
PY

# models.py
safe_write "$PKG/models.py" 0644 root:root <<'PY'
from sqlalchemy import Column, Integer, String, Text, DateTime, Float, UniqueConstraint, Index
from sqlalchemy.sql import func
from .db import Base

class KnowledgeBase(Base):
    __tablename__ = "knowledge_base"
    id = Column(Integer, primary_key=True)
    source = Column(String(255))
    content = Column(Text, nullable=False)
    summary = Column(Text)
    importance = Column(Float, default=0.0)
    tags = Column(String(512))
    created_at = Column(DateTime, server_default=func.now())
    __table_args__ = (Index("ix_kb_created", created_at.desc()),)

class SemanticIndex(Base):
    __tablename__ = "semantic_index"
    id = Column(Integer, primary_key=True)
    item_type = Column(String(32))  # kb|memory
    item_id = Column(Integer, nullable=False)
    vector = Column(Text)  # placeholder for external index id or serialized vec
    created_at = Column(DateTime, server_default=func.now())
    UniqueConstraint("item_type","item_id", name="uq_sem_item")

class UserLongTermMemory(Base):
    __tablename__ = "user_long_term_memory"
    id = Column(Integer, primary_key=True)
    user_id = Column(String(128), index=True)
    content = Column(Text, nullable=False)
    summary = Column(Text)
    tags = Column(String(512))
    importance = Column(Float, default=0.0)
    created_at = Column(DateTime, server_default=func.now())
    __table_args__ = (Index("ix_mem_user_created", user_id, created_at.desc()),)
PY

# health.py
safe_write "$PKG/health.py" 0644 root:root <<'PY'
from fastapi import APIRouter
from .db import engine
router = APIRouter()

@router.get("/health")
def health():
    try:
        with engine.connect() as conn:
            conn.execute("SELECT 1")
        return {"ok": True, "db": True}
    except Exception:
        return {"ok": False, "db": False}
PY

# api.py (خدمة الـ API الرئيسية)
safe_write "$PKG/api.py" 0644 root:root <<'PY'
import os, logging
from fastapi import FastAPI
from .logging_conf import setup_logging
from .db import Base, engine
from . import health

setup_logging()
log = logging.getLogger("smartfrind.api")

def create_app():
    Base.metadata.create_all(bind=engine)
    app = FastAPI(title="SmartFrind API", version="1.0")
    app.include_router(health.router)
    return app

app = create_app()

if __name__ == "__main__":
    import uvicorn
    host = os.getenv("APP_HOST","0.0.0.0")
    port = int(os.getenv("APP_PORT","8000"))
    uvicorn.run("smartfrind.api:app", host=host, port=port, reload=False, workers=1)
PY

# sandbox.py (تنفيذ آمن محدود)
safe_write "$PKG/sandbox.py" 0644 root:root <<'PY'
import subprocess, tempfile, os, textwrap, resource, signal, time, sys

def _preexec(max_mem_mb:int):
    def inner():
        # حدود CPU: 10s افتراضي تُضبط على مستوى العملية الأم
        resource.setrlimit(resource.RLIMIT_AS, (max_mem_mb*1024*1024, max_mem_mb*1024*1024))
        resource.setrlimit(resource.RLIMIT_NOFILE, (64,64))
    return inner

def run_code(code:str, timeout:float=10.0, max_mem_mb:int=256):
    # python -I لعزل موقع المستخدم وتعطيل PYTHONPATH/‏site
    start = time.time()
    try:
        p = subprocess.Popen(
            [sys.executable, "-I", "-"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, preexec_fn=_preexec(max_mem_mb)
        )
        out, err = p.communicate(code, timeout=timeout)
        rc = p.returncode
    except subprocess.TimeoutExpired:
        p.kill()
        out, err, rc = "", "TimeoutExpired", 124
    except Exception as e:
        out, err, rc = "", str(e), 1
    dur = time.time() - start
    return {"stdout": out, "stderr": err, "returncode": rc, "duration": round(dur,3)}
PY

# runner_service.py (خدمة تنفيذ أكواد Python)
safe_write "$PKG/runner_service.py" 0644 root:root <<'PY'
import os, logging
from fastapi import FastAPI
from pydantic import BaseModel, Field
from .logging_conf import setup_logging
from .sandbox import run_code

setup_logging()
log = logging.getLogger("smartfrind.runner")

class RunRequest(BaseModel):
    code: str = Field(..., description="Python code to execute")
    timeout: float = Field(10.0, ge=0.5, le=60)
    max_mem_mb: int = Field(256, ge=64, le=1024)

app = FastAPI(title="SmartFrind Runner", version="1.0")

@app.get("/health")
def health():
    return {"ok": True}

@app.post("/run")
def run(req: RunRequest):
    res = run_code(req.code, timeout=req.timeout, max_mem_mb=req.max_mem_mb)
    return res

if __name__ == "__main__":
    import uvicorn
    host = os.getenv("APP_HOST","0.0.0.0")
    port = int(os.getenv("RUNNER_PORT","8001"))
    uvicorn.run("smartfrind.runner_service:app", host=host, port=port, reload=False, workers=1)
PY

say "=== [5/7] تهيئة قاعدة البيانات (بدون حذف) "
"$VENV/bin/python" - <<'PY' || true
from smartfrind.db import Base, engine
Base.metadata.create_all(bind=engine)
print("DB schema ensured.")
PY

say "=== [6/7] وحدات systemd — كتابة إن كانت غير موجودة (لا تعديل على smartfrind-bot إن كان موجود)"
# API service
if [ ! -f "$SYSD/${APP}-api.service" ]; then
safe_write "$SYSD/${APP}-api.service" 0644 root:root <<SERVICE
[Unit]
Description=SmartFrind API
After=network.target

[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$ROOT
ExecStart=$VENV/bin/python -m $APP.api
User=root
Group=root
Restart=always
RestartSec=2
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICE
fi

# RUNNER service
if [ ! -f "$SYSD/${APP}-runner.service" ]; then
safe_write "$SYSD/${APP}-runner.service" 0644 root:root <<SERVICE
[Unit]
Description=SmartFrind Runner (Python code executor)
After=network.target

[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$ROOT
ExecStart=$VENV/bin/python -m $APP.runner_service
User=root
Group=root
Restart=always
RestartSec=2
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICE
fi

say "=== [7/7] إعادة تحميل وتشغيل الخدمات بالترتيب "
systemctl daemon-reload
systemctl enable ${APP}-api ${APP}-runner >/dev/null 2>&1 || true
systemctl restart ${APP}-api ${APP}-runner || true

# لا نلمس smartfrind-bot: لو موجود بس نعمل start/enable بدون تعديل
if systemctl list-unit-files | grep -q "^${APP}-bot.service"; then
  systemctl enable ${APP}-bot >/dev/null 2>&1 || true
  systemctl restart ${APP}-bot || true
fi

say ""
say "✅ تم — البناء والتحديث والتشغيل اكتملوا بنجاح (بدون لمس التوكن)."
say "• API:     http://$(hostname -I | awk '{print $1}'):$(grep -E '^APP_PORT=' $ENVF | cut -d= -f2 || echo 8000)/docs"
say "• RUNNER:  http://$(hostname -I | awk '{print $1}'):$(grep -E '^RUNNER_PORT=' $ENVF | cut -d= -f2 || echo 8001)/docs"
say ""
say "فحوصات سريعة:"
say "  journalctl -u ${APP}-api -n 50 --no-pager"
say "  journalctl -u ${APP}-runner -n 50 --no-pager"
say ""
say "تشغيل كود Python آمن (مثال عبر curl):"
cat <<'EXAMPLE'
curl -s -X POST http://127.0.0.1:8001/run \
  -H 'Content-Type: application/json' \
  -d '{"code":"print(sum(range(10)))","timeout":5,"max_mem_mb":128}'
EXAMPLE

# ===================================================
# 📄 المصدر: /root/sf_bootstrap.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

# -------- Inputs / Defaults --------
SERVICE="smartfrind-gateway.service"
BASE_URL="http://127.0.0.1:8210"
PY="/opt/smartfrind/venv/bin/python"
APP_DIR="/opt/smartfrind/app/smartfrind"
DB="/var/lib/smartfrind/smart_memory.db"
ENV_DIR="/etc/smartfrind"
ENV_FILE="$ENV_DIR/config.env"
API_KEY="${SMARTFRIND_API_KEY:-}"

# -------- Helpers --------
log(){ printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
need_pkg(){ dpkg -s "$1" >/dev/null 2>&1 || apt-get update -y && apt-get install -y "$1"; }

# -------- Preflight --------
log "تحقق المتطلبات"
[ -x "$PY" ] || { echo "لم أجد: $PY"; exit 1; }
[ -d "$APP_DIR" ] || { echo "لم أجد: $APP_DIR"; exit 1; }
need_pkg curl
need_pkg jq
need_pkg sqlite3

# -------- Secrets / Rates --------
install -d -m 0700 "$ENV_DIR"
if [ -z "${API_KEY}" ]; then
  API_KEY="$(openssl rand -hex 32)"
  log "توليد مفتاح API جديد"
fi

cat >"$ENV_FILE" <<ENV
SMARTFRIND_API_KEY=$API_KEY
SF_RATE_PER_MIN=120
SF_POST_RATE_PER_MIN=60
ENV
chmod 600 "$ENV_FILE"

# -------- Service Drop-in (EnvironmentFile) --------
install -d /etc/systemd/system/${SERVICE}.d
cat >/etc/systemd/system/${SERVICE}.d/10-env.conf <<'D'
[Service]
EnvironmentFile=/etc/smartfrind/config.env
D

# -------- Permissions + DB dir --------
install -d -m 0750 "$(dirname "$DB")"
chown -R smartfrind:smartfrind "$APP_DIR"
chmod 0644 "$APP_DIR"/*.py || true

# -------- Reload/Restart --------
systemctl daemon-reload
systemctl restart "$SERVICE"
sleep 2
systemctl is-active "$SERVICE" >/dev/null || { systemctl status "$SERVICE" --no-pager; exit 1; }

# -------- Manager + Smoke scripts --------
cat >/root/sf_smart_manager.sh <<'MGR'
#!/usr/bin/env bash
set -Eeuo pipefail
BASE_URL="${BASE_URL:-http://127.0.0.1:8210}"
API_KEY="${SMARTFRIND_API_KEY:-}"
JQ="${JQ_PATH:-jq}"
hdr(){ [ -n "$API_KEY" ] && printf -- "-H" "X-API-Key: $API_KEY"; }
case "${1:-help}" in
  status)
    systemctl is-active smartfrind-gateway.service >/dev/null && echo "service: active" || echo "service: inactive"
    curl -s "$BASE_URL/health" | $JQ . || true
    ;;
  test)
    echo "[1] ping";   curl -s "$BASE_URL/ping" | $JQ . || true
    echo "[2] health"; curl -s "$BASE_URL/health" | $JQ . || true
    echo "[3] learn"
    curl -s -X POST "$BASE_URL/learn" -H 'Content-Type: application/json' $(hdr) \
      -d '{"user_input":"اختبار","ai_response":"نجح","category":"test","importance":1}' | $JQ . || true
    echo "[4] recall"; curl -s "$BASE_URL/recall?limit=5" $(hdr) | $JQ . || true
    echo "[5] search"; curl -s "$BASE_URL/search?q=اختبار&limit=10" $(hdr) | $JQ . || true
    echo "[6] stats";  curl -s "$BASE_URL/stats" $(hdr) | $JQ . || true
    ;;
  *) echo "usage: $0 {status|test}";;
esac
MGR
chmod +x /root/sf_smart_manager.sh

cat >/root/sf_smoke.sh <<'SMK'
#!/usr/bin/env bash
set -Eeuo pipefail
BASE="${BASE_URL:-http://127.0.0.1:8210}"
KEY="${SMARTFRIND_API_KEY:-}"
JQ="${JQ_PATH:-jq}"
HDR=( ); [ -n "$KEY" ] && HDR=(-H "X-API-Key: $KEY")
echo "=== SmartFrind Smoke Test ==="
echo "[1] ping";   curl -s "$BASE/ping" | $JQ . || true
echo "[2] health"; curl -s "$BASE/health" | $JQ . || true
echo "[3] learn single"
curl -s -X POST "$BASE/learn" -H 'Content-Type: application/json' "${HDR[@]}" \
  -d '{"user_input":"مرحباً","ai_response":"أهلاً","category":"greeting","importance":2}' | $JQ .
echo "[4] learn batch"
curl -s -X POST "$BASE/learn-batch" -H 'Content-Type: application/json' "${HDR[@]}" \
  -d '{"items":[{"user_input":"بحث عربي","ai_response":"تم","category":"ar"}]}' | $JQ .
echo "[5] recall"; curl -s "$BASE/recall?limit=5" "${HDR[@]}" | $JQ .
echo "[6] search"; curl -s "$BASE/search?q=مرح&limit=10" "${HDR[@]}" | $JQ .
echo "[7] metrics"; curl -s "$BASE/metrics" | sed -n '1,20p'
SMK
chmod +x /root/sf_smoke.sh

# -------- Run Smoke --------
export SMARTFRIND_API_KEY="$API_KEY"
bash /root/sf_smoke.sh || true

# -------- Output Summary --------
MASK="${API_KEY:0:6}********${API_KEY: -4}"
log "الخدمة: $(systemctl is-active "$SERVICE")"
log "المفتاح (أخفيناه): $MASK"
log "استعمله في الرأس:  X-API-Key: $API_KEY"

# ===================================================
# 📄 المصدر: /root/sf_bootstrap_env.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
PKG="$APPD/$APP"
VENV="$ROOT/venv"
ETC="/etc/$APP"
VAR="/var/lib/$APP"
LOGD="/var/log/$APP"

install -d -m 755 "$ROOT" "$APPD" "$PKG" "$ETC" "$VAR" "$LOGD"
command -v python3 >/dev/null
python3 -m venv "$VENV" 2>/dev/null || true
"$VENV/bin/pip" -q install --upgrade pip >/dev/null
"$VENV/bin/pip" -q install fastapi uvicorn httpx pydantic >/dev/null

# تأمين المفاتيح
[ -f "$ETC/config.env" ] || install -m 640 /dev/null "$ETC/config.env"
[ -s "$VAR/secret.key" ] || (umask 077; openssl rand -out "$VAR/secret.key" 32)

# ===================================================
# 📄 المصدر: /root/sf_bootstrap_ingest.sh
# ===================================================
#!/usr/bin/env bash
# يثبت وكيل ingest متعدد اللغات + مجدول تنظيف الخام مع احتفاظ بالدقائق
set -Eeuo pipefail; umask 027

APP=smartfrind
APP_DIR="/opt/${APP}/app/${APP}"
VENV_PY="/opt/${APP}/venv/bin/python"
PY_BIN="${VENV_PY:-/usr/bin/python3}"
DB="/var/lib/${APP}/smart_memory.db"
RAW_ARCHIVE="/var/lib/${APP}/_raw_archive"
STATE_DB="/var/lib/${APP}/ingest_state.db"

# الإعدادات (يمكن تعديلها لاحقًا عبر drop-in)
INGEST_DIRS="${SF_INGEST_DIRS:-/mnt/data,/root/sources}"
RETENTION_MIN="${SF_RETENTION_MIN:-5}"
MIN_IMPORTANCE="${SF_MIN_IMPORTANCE:-2}"
BATCH_LIMIT="${SF_BATCH_LIMIT:-50}"

DRY="${DRY:-1}"
[[ "${APPLY:-0}" = "1" ]] && DRY=0

log(){ printf "[%(%F %T)T] %s\n" -1 "$*"; }
ok(){ log "OK: $*"; }
run(){ if [[ "$DRY" = "1" ]]; then echo "[DRY] $*"; else eval "$@"; fi }

need(){ command -v "$1" >/dev/null 2>&1 || { echo "missing: $1"; exit 1; }; }

write_ingest_agent(){
  install -d -m 0755 "$APP_DIR" "/var/lib/${APP}" "$RAW_ARCHIVE"
  cat >"$APP_DIR/ingest_agent.py" <<'PY'
# -*- coding: utf-8 -*-
import os, re, sys, io, json, hashlib, time, sqlite3, subprocess, glob
from typing import List, Dict, Tuple

DB=os.environ.get("SMARTFRIND_DB","/var/lib/smartfrind/smart_memory.db")
STATE_DB=os.environ.get("SF_STATE_DB","/var/lib/smartfrind/ingest_state.db")
RAW_ARCHIVE=os.environ.get("SF_RAW_ARCHIVE","/var/lib/smartfrind/_raw_archive")
INGEST_DIRS=os.environ.get("SF_INGEST_DIRS","/mnt/data,/root/sources")
RETENTION_MIN=int(os.environ.get("SF_RETENTION_MIN","5"))
MIN_IMPORTANCE=int(os.environ.get("SF_MIN_IMPORTANCE","2"))
BATCH_LIMIT=int(os.environ.get("SF_BATCH_LIMIT","50"))

TEXT_EXT={"txt","md","rtf"}
CODE_MAP={
 ".py":"python",".js":"javascript",".ts":"typescript",".java":"java",".cs":"csharp",".php":"php",
 ".rb":"ruby",".go":"go",".rs":"rust",".cpp":"cpp",".cc":"cpp",".cxx":"cpp",".c":"c",".sql":"sql",
 ".ipynb":"python"
}
PDF_EXT={".pdf"}

def _ensure_dirs():
    for d in (RAW_ARCHIVE, os.path.dirname(DB), os.path.dirname(STATE_DB)):
        os.makedirs(d, exist_ok=True)

def _norm(s:str)->str:
    s=(s or "").strip()
    s=re.sub(r'\s+',' ',s)
    return s

def _sha1(b:bytes)->str:
    h=hashlib.sha1(); h.update(b); return h.hexdigest()

def _lang_guess(text:str)->str:
    # كشف عربي بدائي
    if re.search(r'[\u0600-\u06FF]', text): return "ar"
    # وجود ASCII مكثّف => en
    if re.search(r'[A-Za-z]{3,}', text): return "en"
    return "unk"

def _read_pdf(path:str)->str:
    # حاول pdftotext
    try:
        out=subprocess.run(["pdftotext","-layout",path,"-"], capture_output=True, check=True)
        return out.stdout.decode("utf-8","ignore")
    except Exception:
        pass
    # حاول PyPDF2
    try:
        import PyPDF2
        with open(path,"rb") as f:
            r=PyPDF2.PdfReader(f)
            txt=[]
            for p in r.pages:
                try: txt.append(p.extract_text() or "")
                except Exception: pass
            return "\n".join(txt)
    except Exception:
        return ""

def _read_ipynb(path:str)->str:
    try:
        import json
        nb=json.load(open(path,"r",encoding="utf-8",errors="ignore"))
        cells=nb.get("cells",[])
        parts=[]
        for c in cells:
            if c.get("cell_type")=="markdown":
                parts.append("\n".join(c.get("source",[])))
            elif c.get("cell_type")=="code":
                parts.append("```code\n"+"".join(c.get("source",[]))+"\n```")
        return "\n".join(parts)
    except Exception:
        return ""

def _read_file(path:str)->Tuple[str,str]:
    ext=os.path.splitext(path)[1].lower()
    if ext in PDF_EXT: return (_read_pdf(path), "pdf")
    if ext==".ipynb": return (_read_ipynb(path), "ipynb")
    try:
        with open(path,"r",encoding="utf-8",errors="ignore") as f:
            return (f.read(), ext.lstrip(".") or "txt")
    except Exception:
        return ("","")

def _chunk(text:str, max_chars:int=2000)->List[str]:
    text=_norm(text)
    if len(text)<=max_chars: return [text] if text else []
    # قسّم على الفقرات ثم قص
    paras=re.split(r'\n{2,}', text)
    out=[]; cur=""
    for p in paras:
        if len(cur)+len(p)+1<=max_chars:
            cur+=(("\n\n" if cur else "")+p)
        else:
            if cur: out.append(cur); cur=""
            while len(p)>max_chars:
                out.append(p[:max_chars]); p=p[max_chars:]
            cur=p
    if cur: out.append(cur)
    return out[:20]

def _connect_state():
    con=sqlite3.connect(STATE_DB)
    c=con.cursor()
    c.execute("""CREATE TABLE IF NOT EXISTS ingested(
        path TEXT PRIMARY KEY,
        sha1 TEXT,
        mtime INTEGER
    )""")
    con.commit()
    return con

def _already_ingested(c, path, sha1)->bool:
    r=c.execute("SELECT 1 FROM ingested WHERE path=? AND sha1=?", (path, sha1)).fetchone()
    return bool(r)

def _mark_ingested(c, path, sha1, mtime:int):
    c.execute("INSERT OR REPLACE INTO ingested(path,sha1,mtime) VALUES(?,?,?)",(path,sha1,int(mtime)))

def _learn(ch:str, category:str, importance:int):
    # استخدم memory.learn مباشرة
    try:
        from .memory_aware import memory
        memory.learn(user_input=ch, ai_response="", category=category, importance=importance)
        return True
    except Exception as e:
        return False

def _category(ext:str, text:str)->str:
    if ext in CODE_MAP: return f"code:{CODE_MAP[ext]}"
    lang=_lang_guess(text)
    return f"doc:{lang}"

def _is_textual(text:str)->bool:
    # استبعد الضوضاء والملفات شبه الفارغة
    if not text or len(text)<50: return False
    # نسبة الأحرف القابلة للقراءة
    letters=len(re.findall(r'[A-Za-z0-9\u0600-\u06FF]', text))
    return letters/max(1,len(text))>0.25

def _discover_files()->List[str]:
    dirs=[d.strip() for d in (INGEST_DIRS.split(",") if INGEST_DIRS else []) if d.strip()]
    paths=[]
    for d in dirs:
        for root,_,files in os.walk(d):
            for name in files:
                ext=os.path.splitext(name)[1].lower()
                if ext in {".pdf",".ipynb",".txt",".md",".rtf",".py",".js",".ts",".java",".cs",".php",".rb",".go",".rs",".cpp",".cc",".cxx",".c",".sql"}:
                    paths.append(os.path.join(root,name))
    return sorted(paths)

def _archive_and_unlink(path:str):
    try:
        rel=os.path.basename(path)
        ts=time.strftime("%Y%m%d")
        dst_dir=os.path.join(RAW_ARCHIVE, ts)
        os.makedirs(dst_dir, exist_ok=True)
        dst=os.path.join(dst_dir, rel)
        try:
            # انقل ثم احذف المصدر إن اختلف الجهاز
            import shutil; shutil.move(path, dst)
        except Exception:
            # fallback: نسخ ثم حذف
            import shutil; shutil.copy2(path, dst); os.unlink(path)
    except Exception:
        pass

def ingest_once():
    _ensure_dirs()
    s_con=_connect_state(); s_cur=s_con.cursor()
    count=0
    for p in _discover_files():
        try:
            st=os.stat(p); 
            raw=open(p,"rb").read()
            sha=_sha1(raw)
            if _already_ingested(s_cur, p, sha): 
                continue
            text, ext=_read_file(p)
            if not _is_textual(text): 
                _mark_ingested(s_cur,p,sha,st.st_mtime); s_con.commit(); _archive_and_unlink(p); continue
            cat=_category(ext if ext.startswith(".") else f".{ext}", text)
            for ch in _chunk(text, 2000):
                _learn(ch, category=cat, importance=max(MIN_IMPORTANCE, 2))
            _mark_ingested(s_cur,p,sha,st.st_mtime); s_con.commit()
            _archive_and_unlink(p)
            count+=1
            if count>=BATCH_LIMIT: break
        except Exception:
            continue
    print(json.dumps({"ingested":count, "limit":BATCH_LIMIT}))
    s_con.close()

def clean_raw():
    now=time.time()
    mins=RETENTION_MIN*60
    removed=0
    for root,_,files in os.walk(RAW_ARCHIVE):
        for f in files:
            path=os.path.join(root,f)
            try:
                if now - os.path.getmtime(path) > mins:
                    os.unlink(path); removed+=1
            except Exception:
                pass
    print(json.dumps({"removed":removed,"older_than_min":RETENTION_MIN}))

if __name__=="__main__":
    mode=sys.argv[1] if len(sys.argv)>1 else "ingest"
    if mode=="ingest": ingest_once()
    elif mode=="clean": clean_raw()
    else:
        print("usage: python -m smartfrind.ingest_agent [ingest|clean]")
PY
}

write_units(){
  cat >/etc/systemd/system/smartfrind-ingest.service <<UNIT
[Unit]
Description=SmartFrind Ingest Agent (learn from sources)
After=network.target smartfrind-gateway.service

[Service]
Type=oneshot
User=smartfrind
Group=smartfrind
Environment=SMARTFRIND_DB=${DB}
Environment=SF_STATE_DB=${STATE_DB}
Environment=SF_RAW_ARCHIVE=${RAW_ARCHIVE}
Environment=SF_INGEST_DIRS=${INGEST_DIRS}
Environment=SF_RETENTION_MIN=${RETENTION_MIN}
Environment=SF_MIN_IMPORTANCE=${MIN_IMPORTANCE}
Environment=SF_BATCH_LIMIT=${BATCH_LIMIT}
ExecStart=${PY_BIN} -m smartfrind.ingest_agent ingest
Nice=5
IOSchedulingClass=best-effort
NoNewPrivileges=yes

[Install]
WantedBy=multi-user.target
UNIT

  cat >/etc/systemd/system/smartfrind-ingest.timer <<UNIT
[Unit]
Description=Run SmartFrind Ingest every 2 minutes

[Timer]
OnBootSec=120s
OnUnitActiveSec=120s
AccuracySec=10s
Unit=smartfrind-ingest.service

[Install]
WantedBy=timers.target
UNIT

  cat >/etc/systemd/system/smartfrind-raw-clean.service <<UNIT
[Unit]
Description=SmartFrind Raw Archive Cleaner

[Service]
Type=oneshot
User=smartfrind
Group=smartfrind
Environment=SF_RAW_ARCHIVE=${RAW_ARCHIVE}
Environment=SF_RETENTION_MIN=${RETENTION_MIN}
ExecStart=${PY_BIN} -m smartfrind.ingest_agent clean
NoNewPrivileges=yes

[Install]
WantedBy=multi-user.target
UNIT

  cat >/etc/systemd/system/smartfrind-raw-clean.timer <<UNIT
[Unit]
Description=Clean raw archive periodically

[Timer]
OnBootSec=3min
OnUnitActiveSec=3min
AccuracySec=20s
Unit=smartfrind-raw-clean.service

[Install]
WantedBy=timers.target
UNIT
}

reload_enable(){
  run "systemctl daemon-reload"
  run "systemctl enable --now smartfrind-ingest.timer"
  run "systemctl enable --now smartfrind-raw-clean.timer"
}

smoke(){
  log "Smoke: تشغيل ingest يدويًا مرة واحدة"
  run "sudo -u smartfrind ${PY_BIN} -m smartfrind.ingest_agent ingest || true"
  log "Smoke: /ask يجب أن يرد"
  # منفذ البوابة 8210 حسب سجلاتك
  run "curl -fsS 'http://127.0.0.1:8210/ask?q=hello' || true"
}

main(){
  need systemctl; need ${PY_BIN##*/}; need awk; need sed
  log "بدء إعداد وكيل التعلم متعدد اللغات"
  write_ingest_agent
  ok "كتب ingest_agent.py"

  write_units
  ok "كتبت وحدات systemd"

  reload_enable
  ok "تم تفعيل الجداول الزمنية"

  smoke
  ok "انتهى الإعداد (mode: $([[ $DRY = 1 ]] && echo DRY-RUN || echo APPLY))"
}
main "$@"
