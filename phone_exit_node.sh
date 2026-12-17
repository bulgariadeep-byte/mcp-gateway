#!/usr/bin/env bash
# إعداد وإدارة هاتف Redmi 14C كعقدة خروج/وكيل شبكة (Exit / SOCKS / HTTP Proxy Node) لـ GitHub Codespace

PHONE_IP="100.71.171.94"
PHONE_PORT="8022"
LOCAL_SOCKS_PORT="1080"
LOCAL_HTTP_PORT="8118"
STATE_FILE="/tmp/phone_exit_node.state"
LOG_FILE="/tmp/phone_exit_node.log"
SMART_NOTIFY="/workspaces/mcp-gateway/smart_notify.sh"

log_exit() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
  tail -n 150 "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE" 2>/dev/null || true
}

notify_exit() {
  local level="$1"
  local title="$2"
  local msg="$3"
  local tag="$4"
  if [ -x "$SMART_NOTIFY" ]; then
    "$SMART_NOTIFY" "$level" "$title" "$msg" "$tag" "never"
  fi
}

ssh_phone() {
  ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
    -o ConnectTimeout=6 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
    -p "$PHONE_PORT" "$PHONE_IP" "$1" 2>/dev/null
}

ensure_phone_proxy() {
  # التحقق من وجود أداة بروكسي خفيفة على الهاتف أو تشغيل وكيل بايثون محلي على 127.0.0.1:18080 داخل Termux
  ssh_phone "
    termux-wake-lock 2>/dev/null || true
    pgrep -x sshd >/dev/null || sshd >/dev/null 2>&1 || true
    if command -v microsocks >/dev/null 2>&1; then
      pgrep -x microsocks >/dev/null || nohup microsocks -i 127.0.0.1 -p 18080 >/dev/null 2>&1 &
    elif command -v python3 >/dev/null 2>&1; then
      if ! pgrep -f 'phone_socks_relay.py' >/dev/null 2>&1; then
        cat << 'PYEOF' > ~/phone_socks_relay.py
import socket, select, threading, struct

HOST = '127.0.0.1'
PORT = 18080

def pipe(src, dst):
    try:
        while True:
            r, _, _ = select.select([src], [], [], 15)
            if not r:
                break
            data = src.recv(4096)
            if not data:
                break
            dst.sendall(data)
    except Exception:
        pass
    finally:
        try: src.close()
        except Exception: pass
        try: dst.close()
        except Exception: pass

def handle_client(conn):
    try:
        hdr = conn.recv(2)
        if len(hdr) < 2 or hdr[0] != 5:
            conn.close()
            return
        nmethods = hdr[1]
        conn.recv(nmethods)
        conn.sendall(b'\x05\x00')

        req = conn.recv(4)
        if len(req) < 4 or req[1] != 1:
            conn.close()
            return
        atyp = req[3]
        if atyp == 1:
            addr = socket.inet_ntoa(conn.recv(4))
        elif atyp == 3:
            ln = conn.recv(1)[0]
            addr = conn.recv(ln).decode('utf-8', errors='ignore')
        elif atyp == 4:
            addr = socket.inet_ntop(socket.AF_INET6, conn.recv(16))
        else:
            conn.close()
            return
        port = struct.unpack('!H', conn.recv(2))[0]

        remote = socket.create_connection((addr, port), timeout=10)
        reply = b'\x05\x00\x00\x01' + socket.inet_aton('0.0.0.0') + struct.pack('!H', 0)
        conn.sendall(reply)

        t1 = threading.Thread(target=pipe, args=(conn, remote), daemon=True)
        t2 = threading.Thread(target=pipe, args=(remote, conn), daemon=True)
        t1.start(); t2.start()
        t1.join(); t2.join()
    except Exception:
        try: conn.close()
        except Exception: pass

def main():
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((HOST, PORT))
    srv.listen(64)
    while True:
        c, _ = srv.accept()
        threading.Thread(target=handle_client, args=(c,), daemon=True).start()

if __name__ == '__main__':
    main()
PYEOF
        nohup python3 ~/phone_socks_relay.py > ~/phone_socks_relay.log 2>&1 </dev/null >/dev/null &
      fi
    fi
  " >/dev/null 2>&1 || return 1
  return 0
}

ensure_local_tunnel() {
  # فتح نفق SSH ديناميكي SOCKS5 من Codespace عبر Tailscale إلى الهاتف على المنفذ المحلي 1080
  if ! pgrep -f "ssh .* -D ${LOCAL_SOCKS_PORT} .*${PHONE_IP}" >/dev/null 2>&1; then
    nohup ssh -N -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
      -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
      -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
      -D "${LOCAL_SOCKS_PORT}" -p "${PHONE_PORT}" "${PHONE_IP}" >/tmp/ssh_exit_tunnel.log 2>&1 </dev/null >/dev/null &
    sleep 2
  fi
}

test_exit_ip() {
  curl -s --max-time 10 --socks5-hostname "127.0.0.1:${LOCAL_SOCKS_PORT}" "https://api.ipify.org" 2>/dev/null || echo "UNAVAILABLE"
}

case "${1:-status}" in
  start)
    if ensure_phone_proxy && ensure_local_tunnel; then
      EXIT_IP=$(test_exit_ip)
      echo "ACTIVE:${EXIT_IP}" > "$STATE_FILE"
      log_exit "Exit node started via Redmi 14C -> Exit IP: ${EXIT_IP}"
      echo "EXIT_NODE_ACTIVE SOCKS5=127.0.0.1:${LOCAL_SOCKS_PORT} EXIT_IP=${EXIT_IP}"
    else
      echo "FAILED" > "$STATE_FILE"
      log_exit "Failed to start phone exit node tunnel."
      notify_exit "warning" "عقدة خروج الهاتف" "تعذر تشغيل نفق الخروج عبر Redmi 14C حالياً" "phone_exit_node"
      echo "EXIT_NODE_FAILED"
    fi
    ;;
  stop)
    pkill -f "ssh .* -D ${LOCAL_SOCKS_PORT} .*${PHONE_IP}" 2>/dev/null || true
    echo "STOPPED" > "$STATE_FILE"
    log_exit "Exit node stopped."
    echo "EXIT_NODE_STOPPED"
    ;;
  status|*)
    ensure_local_tunnel
    EXIT_IP=$(test_exit_ip)
    echo "SOCKS5=127.0.0.1:${LOCAL_SOCKS_PORT} EXIT_IP=${EXIT_IP}"
    ;;
esac
