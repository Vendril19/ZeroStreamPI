#!/usr/bin/env python3
from __future__ import annotations
import os, re, subprocess, secrets, pathlib, json, shutil
from flask import Flask, render_template, request, redirect, url_for, flash, jsonify

APP_IF_WIFI = os.getenv("ZS_WIFI_IF","wlan0")
APP_IF_WAN  = os.getenv("ZS_WAN_IF","eth0")
HOSTAPD = "/etc/hostapd/hostapd.conf"
AP_IP = os.getenv("ZS_AP_IP","10.10.0.1")
CERT = "/etc/zerostream/certs/zerostream.crt"
KEY  = "/etc/zerostream/certs/zerostream.key"
STATE = {"token": secrets.token_hex(16)}

app = Flask(__name__)
app.secret_key = secrets.token_hex(16)

def run(cmd:list[str]) -> tuple[int,str,str]:
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    out, err = p.communicate()
    return p.returncode, out.strip(), err.strip()

def iptables_rule_present(chain:str, rule:list[str], table:str|None=None)->bool:
    cmd = ["iptables"]
    if table:
        cmd += ["-t", table]
    cmd += ["-C", chain, *rule]
    code, _, _ = run(cmd)
    return code == 0

def iptables_delete_rule(chain:str, rule:list[str], table:str|None=None)->bool:
    if iptables_rule_present(chain, rule, table):
        cmd = ["iptables"]
        if table:
            cmd += ["-t", table]
        cmd += ["-D", chain, *rule]
        run(cmd)
        return True
    return False

def read_hostapd()->dict:
    data = {"ssid":"", "psk":""}
    try:
        txt = pathlib.Path(HOSTAPD).read_text()
        m = re.search(r"^ssid=(.*)$", txt, re.M); data["ssid"]=m.group(1) if m else ""
        m = re.search(r"^wpa_passphrase=(.*)$", txt, re.M); data["psk"]=m.group(1) if m else ""
    except Exception: pass
    return data

def write_hostapd(ssid:str, psk:str):
    txt = pathlib.Path(HOSTAPD).read_text()
    txt = re.sub(r"^ssid=.*$", f"ssid={ssid}", txt, flags=re.M)
    txt = re.sub(r"^wpa_passphrase=.*$", f"wpa_passphrase={psk}", txt, flags=re.M)
    pathlib.Path(HOSTAPD).write_text(txt)

def hardened_status()->bool:
    p = pathlib.Path("/etc/overlayroot.conf")
    return p.exists() and "overlayroot=" in p.read_text()

def ip_forward_on()->bool:
    try: return pathlib.Path("/proc/sys/net/ipv4/ip_forward").read_text().strip()=="1"
    except Exception: return False

def masq_present()->bool:
    code, out, _ = run(["iptables","-t","nat","-S"])
    return code==0 and any(("MASQUERADE" in line and APP_IF_WAN in line) for line in out.splitlines())

def passthrough_status()->bool:
    return ip_forward_on() and masq_present()

def media_path()->str:
    p = pathlib.Path("/srv/media")
    try: return str(p.resolve())
    except Exception: return str(p)

def require_token(req)->bool:
    return req.form.get("token","") == STATE["token"]

def uptime_seconds()->float:
    try:
        with open("/proc/uptime","r") as f: return float(f.read().split()[0])
    except Exception: return 0.0

def cpu_temp_c()->float|None:
    p = pathlib.Path("/sys/class/thermal/thermal_zone0/temp")
    try: return int(p.read_text().strip())/1000.0
    except Exception: return None

def disk_usage()->dict:
    total, used, free = shutil.disk_usage("/")
    return {"total": total, "used": used, "free": free}

def dnsmasq_leases()->list[dict]:
    leases = []
    path = pathlib.Path("/var/lib/misc/dnsmasq.leases")
    if not path.exists(): return leases
    try:
        for line in path.read_text().splitlines():
            parts = line.split()
            if len(parts) >= 5:
                ts, mac, ip, name = parts[0], parts[1], parts[2], parts[3]
                leases.append({"ip":ip,"mac":mac,"name":name if name!="*" else ""})
    except Exception: pass
    return leases

def iw_clients()->list[dict]:
    code, out, _ = run(["iw","dev",APP_IF_WIFI,"station","dump"])
    if code!=0: return []
    clients=[]; mac=None
    for line in out.splitlines():
        if "Station " in line:
            mac=line.split()[1]; clients.append({"mac":mac})
    return clients

def service_active(name:str)->bool:
    code, out, _ = run(["systemctl","is-active",name])
    return out.strip()=="active"

@app.route("/", methods=["GET"])
def index():
    ap = read_hostapd()
    return render_template("index.html",
        ap_ip=AP_IP,
        ssid=ap["ssid"], psk=ap["psk"],
        hardened=hardened_status(),
        passthrough=passthrough_status(),
        media=media_path(),
        token=STATE["token"],
    )

@app.get("/status")
def status_html():
    data = collect_status()
    return render_template("status.html", **data, token=STATE["token"], ap_ip=AP_IP)

@app.get("/api/status")
def status_api():
    return jsonify(collect_status())

def collect_status()->dict:
    leases = dnsmasq_leases()
    if not leases:
        leases = iw_clients()
    return {
        "uptime_seconds": uptime_seconds(),
        "cpu_temp_c": cpu_temp_c(),
        "disk": disk_usage(),
        "jellyfin_active": service_active("jellyfin"),
        "ap_active": service_active("hostapd"),
        "dns_active": service_active("dnsmasq"),
        "clients": leases,
    }

@app.post("/reboot")
def reboot():
    if not require_token(request): return redirect(url_for("status_html"))
    subprocess.Popen(["reboot"])
    return "Rebooting…", 200

@app.post("/update-wifi")
def update_wifi():
    if not require_token(request): return redirect(url_for("index"))
    ssid = request.form.get("ssid","").strip()
    psk  = request.form.get("psk","").strip()
    if not (1<=len(ssid)<=32 and 8<=len(psk)<=63):
        flash("Invalid SSID/PSK. SSID 1-32 chars, PSK 8-63.", "error"); return redirect(url_for("index"))
    write_hostapd(ssid, psk)
    run(["systemctl","restart","hostapd"])
    flash("Wi-Fi updated. Clients must reconnect.", "ok")
    return redirect(url_for("index"))

@app.post("/toggle-hardened")
def toggle_hardened():
    if not require_token(request): return redirect(url_for("index"))
    enable = request.form.get("enable") == "1"
    code, out, err = run(["zerostream-ro","enable" if enable else "disable"])
    flash(("Enabled" if enable else "Disabled")+" hardened mode. Reboot to apply.", "ok" if code==0 else "error")
    return redirect(url_for("index"))

@app.post("/toggle-passthrough")
def toggle_passthrough():
    if not require_token(request): return redirect(url_for("index"))
    enable = request.form.get("enable")=="1"
    if enable:
        run(["sysctl","-w","net.ipv4.ip_forward=1"])
        run(["iptables","-A","FORWARD","-i", APP_IF_WIFI, "-o", APP_IF_WAN, "-j","ACCEPT"])
        run(["iptables","-A","FORWARD","-i", APP_IF_WAN, "-o", APP_IF_WIFI, "-m","state","--state","ESTABLISHED,RELATED","-j","ACCEPT"])
        run(["iptables","-t","nat","-A","POSTROUTING","-o", APP_IF_WAN, "-j","MASQUERADE"])
        run(["netfilter-persistent","save"])
        flash("Internet passthrough enabled on "+APP_IF_WAN, "ok")
    else:
        forward_rule = ["-i", APP_IF_WIFI, "-o", APP_IF_WAN, "-j", "ACCEPT"]
        iptables_delete_rule("FORWARD", forward_rule)
        state_rule = ["-i", APP_IF_WAN, "-o", APP_IF_WIFI, "-m", "state", "--state", "ESTABLISHED,RELATED", "-j", "ACCEPT"]
        if not iptables_delete_rule("FORWARD", state_rule):
            conntrack_rule = ["-i", APP_IF_WAN, "-o", APP_IF_WIFI, "-m", "conntrack", "--ctstate", "ESTABLISHED,RELATED", "-j", "ACCEPT"]
            iptables_delete_rule("FORWARD", conntrack_rule)
        masq_rule = ["-o", APP_IF_WAN, "-j", "MASQUERADE"]
        iptables_delete_rule("POSTROUTING", masq_rule, table="nat")
        run(["sysctl","-w","net.ipv4.ip_forward=0"])
        run(["netfilter-persistent","save"])
        flash("Internet passthrough disabled.", "ok")
    return redirect(url_for("index"))

@app.post("/set-media")
def set_media():
    if not require_token(request): return redirect(url_for("index"))
    path = request.form.get("path","").strip()
    if not path:
        flash("Media path empty.", "error"); return redirect(url_for("index"))
    p = pathlib.Path(path)
    if not p.exists():
        flash("Path does not exist.", "error"); return redirect(url_for("index"))
    target = str(p.resolve())
    srv = pathlib.Path("/srv/media")
    try:
        if srv.is_symlink() or srv.is_file(): srv.unlink(missing_ok=True)
    except Exception: pass
    if not srv.exists():
        srv.symlink_to(target)
    try: subprocess.run(["chown","-R","jellyfin:jellyfin",target], check=False)
    except Exception: pass
    subprocess.run(["systemctl","restart","jellyfin"], check=False)
    flash(f"Media path set to {target}. Jellyfin restarted.", "ok")
    return redirect(url_for("index"))

@app.post("/shutdown")
def shutdown():
    if not require_token(request): return redirect(url_for("index"))
    subprocess.Popen(["shutdown","-h","now"])
    return "Shutting down…", 200

@app.get("/health")
def health():
    return json.dumps({"ok":True}), 200, {"Content-Type":"application/json"}

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=443, ssl_context=(CERT, KEY))
