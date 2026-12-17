import subprocess
import json
from mcp.server.fastmcp import FastMCP

mcp = FastMCP("TermuxDroid-Gateway", host="0.0.0.0", port=8000)

PHONE_IP = "100.71.171.94"
PHONE_PORT = "8022"

def _exec_phone(command: str, timeout: int = 30) -> str:
    ssh_cmd = [
        "ssh",
        "-o", "StrictHostKeyChecking=no",
        "-o", "UserKnownHostsFile=/dev/null",
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=10",
        "-o", "ProxyCommand=nc -X 5 -x 127.0.0.1:1055 %h %p",
        "-p", PHONE_PORT,
        PHONE_IP,
        command
    ]
    res = subprocess.run(ssh_cmd, capture_output=True, text=True, timeout=timeout)
    return (res.stdout + res.stderr).strip() or "تم التنفيذ بنجاح بدون مخرجات."

@mcp.tool()
def run_phone_bash(command: str) -> str:
    """تنفيذ أمر داخل هاتفك (Termux) عبر Tailscale SSH"""
    return _exec_phone(command)

@mcp.tool()
def run_cloud_bash(command: str) -> str:
    """تنفيذ أمر داخل الـ Codespace مباشرة"""
    res = subprocess.run(command, shell=True, capture_output=True, text=True, timeout=30)
    return (res.stdout + res.stderr).strip() or "تم التنفيذ بنجاح بدون مخرجات."

@mcp.tool()
def phone_status() -> str:
    """فحص شامل وسريع لحالة الهاتف: البطارية، التخزين، الرام، والشبكة"""
    cmd = """echo "=== BATTERY ===" && termux-battery-status 2>/dev/null || echo "N/A"
echo "=== STORAGE ===" && df -h $HOME | tail -n 1
echo "=== MEMORY ===" && free -h | grep Mem
echo "=== UPTIME ===" && uptime"""
    return _exec_phone(cmd)

@mcp.tool()
def phone_torch(state: str) -> str:
    """تشغيل أو إطفاء فلاش الهاتف (state: on أو off)"""
    s = "on" if state.strip().lower() in ("on", "1", "true", "تشغيل") else "off"
    return _exec_phone(f"termux-torch {s}")

@mcp.tool()
def phone_notify(title: str, content: str) -> str:
    """إرسال إشعار فوري يظهر على شاشة هاتفك"""
    return _exec_phone(f"termux-notification -t '{title}' -c '{content}'")

@mcp.tool()
def sync_phone_to_cloud(remote_path: str, cloud_dest: str = "/workspaces/mcp-gateway/synced/") -> str:
    """سحب ملف أو مجلد من الهاتف مباشرة إلى الـ GitHub Codespace عبر SCP"""
    subprocess.run(f"mkdir -p {cloud_dest}", shell=True)
    scp_cmd = [
        "scp", "-r",
        "-o", "StrictHostKeyChecking=no",
        "-o", "UserKnownHostsFile=/dev/null",
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=10",
        "-o", "ProxyCommand=nc -X 5 -x 127.0.0.1:1055 %h %p",
        "-P", PHONE_PORT,
        f"{PHONE_IP}:{remote_path}",
        cloud_dest
    ]
    res = subprocess.run(scp_cmd, capture_output=True, text=True, timeout=60)
    return (res.stdout + res.stderr).strip() or f"تم سحب {remote_path} إلى {cloud_dest} بنجاح."

@mcp.tool()
def sync_cloud_to_phone(cloud_path: str, phone_dest: str = "~/") -> str:
    """إرسال ملف أو مجلد من الـ GitHub Codespace مباشرة إلى الهاتف عبر SCP"""
    scp_cmd = [
        "scp", "-r",
        "-o", "StrictHostKeyChecking=no",
        "-o", "UserKnownHostsFile=/dev/null",
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=10",
        "-o", "ProxyCommand=nc -X 5 -x 127.0.0.1:1055 %h %p",
        "-P", PHONE_PORT,
        cloud_path,
        f"{PHONE_IP}:{phone_dest}"
    ]
    res = subprocess.run(scp_cmd, capture_output=True, text=True, timeout=60)
    return (res.stdout + res.stderr).strip() or f"تم إرسال {cloud_path} إلى الهاتف ({phone_dest}) بنجاح."

@mcp.tool()
def gateway_health() -> str:
    """فحص صحة البوابة الكاملة: Tailscale + Funnel + الهاتف + السحابة"""
    cloud_check = subprocess.run("tailscale status && echo '---' && tailscale funnel status", shell=True, capture_output=True, text=True)
    phone_check = _exec_phone("echo PHONE_OK && pgrep -a sshd | head -n 1")
    return f"=== CLOUD ===\n{cloud_check.stdout.strip()}\n\n=== PHONE ===\n{phone_check}"

if __name__ == "__main__":
    mcp.run(transport="streamable-http")
