#!/usr/bin/env python3
"""Small LAN-only HTTPS launcher for the Logihedron prototype. Python 3.9+."""
import argparse
import hashlib
import http.server
import ipaddress
from pathlib import Path
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parent / "docs"
FILES = {"/"+p.name: p for p in ROOT.iterdir() if p.is_file() and
         p.suffix in {".html", ".css", ".mjs", ".js", ".txt"} and not p.is_symlink()}
FILES["/"] = FILES["/index.html"]
MIME = {".html":"text/html", ".css":"text/css", ".mjs":"text/javascript",
        ".js":"text/javascript", ".txt":"text/plain"}

def lan_ip():
    if sys.platform == "darwin":
        for interface in ("en0","en1","en2","en3","en4","en5"):
            result = subprocess.run(["/usr/sbin/ipconfig","getifaddr",interface],
                                    capture_output=True, text=True)
            if result.returncode == 0 and valid(result.stdout.strip()):
                return result.stdout.strip()
            if result.returncode:
                info = subprocess.run(["/sbin/ifconfig",interface],capture_output=True,text=True)
                for line in info.stdout.splitlines():
                    fields=line.split()
                    if len(fields)>1 and fields[0]=="inet" and valid(fields[1]):
                        return fields[1]
    try:
        return next(ip for ip in socket.gethostbyname_ex(socket.gethostname())[2] if valid(ip))
    except (StopIteration, OSError):
        return None

def valid(ip):
    try:
        a = ipaddress.IPv4Address(ip)
        return a.is_loopback or any(a in ipaddress.ip_network(net) for net in
                                  ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))
    except ipaddress.AddressValueError:
        return False

def generate(folder, ip):
    if not shutil.which("openssl"):
        raise SystemExit("Install OpenSSL or pass --cert and --key.")
    folder = Path(folder)
    config, cert, key = (folder/name for name in ("openssl.cnf","cert.pem","key.pem"))
    config.write_text(f"""[req]
prompt=no
distinguished_name=dn
x509_extensions=ext
[dn]
CN={ip}
[ext]
subjectAltName=IP:{ip},IP:127.0.0.1,DNS:localhost
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
""")
    subprocess.run(["openssl","req","-x509","-nodes","-newkey","rsa:2048","-sha256",
                    "-days","7","-config",str(config),"-keyout",str(key),
                    "-out",str(cert)],check=True,stdout=subprocess.DEVNULL,
                   stderr=subprocess.PIPE)
    return cert, key

class Game(http.server.BaseHTTPRequestHandler):
    def do_HEAD(self):
        self.respond(False)
    def do_GET(self):
        self.respond(True)
    def respond(self, body):
        p = FILES.get(urlsplit(self.path).path)
        if p is None:
            self.send_error(404)
            return
        data = p.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type",MIME[p.suffix]+"; charset=utf-8")
        self.send_header("Content-Length",str(len(data)))
        self.send_header("Cache-Control","no-store")
        self.send_header("Permissions-Policy","xr-spatial-tracking=(self)")
        self.end_headers()
        if body:
            self.wfile.write(data)

def context(cert, key):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.load_cert_chain(str(cert),str(key))
    return ctx

def check(ctx, cert, ip):
    # Test TLS, including hostname verification, without opening any sockets.
    client = ssl.create_default_context(cafile=str(cert))
    ci, co, si, so = [ssl.MemoryBIO() for _ in range(4)]
    a = client.wrap_bio(ci,co,server_hostname=ip)
    b = ctx.wrap_bio(si,so,server_side=True)
    for _ in range(16):
        for peer, incoming, outgoing in ((a,si,co),(b,ci,so)):
            try:
                peer.do_handshake()
            except ssl.SSLWantReadError:
                pass
            incoming.write(outgoing.read())
        if a.version() and b.version():
            a.write(b"logihedron")
            si.write(co.read())
            assert b.read(10)==b"logihedron"
            print("TLS handshake and data transfer passed.",a.version())
            return
    raise RuntimeError("TLS test failed")

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ip",help="Mac LAN IPv4 address")
    parser.add_argument("--port",type=int,default=8843)
    parser.add_argument("--cert",type=Path)
    parser.add_argument("--key",type=Path)
    parser.add_argument("--check",action="store_true",help="test TLS without listening")
    args=parser.parse_args()
    if bool(args.cert)!=bool(args.key):
        parser.error("Provide both --cert and --key.")
    ip=args.ip or lan_ip()
    if not ip or not valid(ip):
        parser.error("Use --ip followed by this computer's private Wi-Fi IPv4 address.")
    with tempfile.TemporaryDirectory(prefix="logihedron-") as tmp:
        cert,key=(args.cert,args.key) if args.cert else generate(tmp,ip)
        ctx=context(cert,key)
        if args.check:
            check(ctx,cert,ip)
            return
        with http.server.ThreadingHTTPServer((ip,args.port),Game) as server:
            server.socket=ctx.wrap_socket(server.socket,server_side=True)
            print(f"Open https://{ip}:{server.server_port}/ on the same Wi-Fi network.")
            if not args.cert:
                print("Temporary self-signed certificate. WebXR may require a trusted certificate.")
                print("Use --cert and --key to supply a certificate trusted by your headset.")
                der=ssl.PEM_cert_to_DER_cert(cert.read_text())
                print("SHA-256",hashlib.sha256(der).hexdigest())
            print("Press Control-C to stop.",flush=True)
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass

if __name__=="__main__":
    main()
