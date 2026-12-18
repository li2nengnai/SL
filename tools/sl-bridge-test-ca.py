"""Creates short-lived synthetic TLS material ONLY in an explicitly given temporary test directory."""
import ipaddress
import pathlib
import sys
from datetime import datetime, timedelta, timezone
from cryptography import x509
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.x509.oid import NameOID, ExtendedKeyUsageOID

p = pathlib.Path(sys.argv[1]).resolve(strict=True)
if not p.is_dir() or not p.name.startswith("sl-bridge-private-test-") or any(p.iterdir()):
    raise SystemExit("fresh temporary test directory required")
now = datetime.now(timezone.utc)
def dn(text): return x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, text)])
def write(name, data):
    with (p / name).open("xb") as f:
        f.write(data)
def create():
    key = ec.generate_private_key(ec.SECP256R1())
    name = dn("SL temporary edge test")
    builder = x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(key.public_key())
    root = builder.serial_number(x509.random_serial_number()).not_valid_before(now - timedelta(minutes=3)).not_valid_after(now+timedelta(days=1)).add_extension(x509.BasicConstraints(ca=True,path_length=0),critical=True).add_extension(x509.KeyUsage(False,False,False,False,False,True,True,False,False),critical=True).sign(key,hashes.SHA256())
    return key,root
def leaves(prefix,key,root,host):
    leafkey=ec.generate_private_key(ec.SECP256R1())
    leaf=x509.CertificateBuilder().subject_name(dn("SL temporary fixture")).issuer_name(root.subject).public_key(leafkey.public_key()).serial_number(x509.random_serial_number()).not_valid_before(now-timedelta(minutes=2)).not_valid_after(now+timedelta(hours=3)).add_extension(x509.BasicConstraints(ca=False,path_length=None),critical=True).add_extension(x509.KeyUsage(True,False,False,False,False,False,False,False,False),critical=True).add_extension(x509.SubjectAlternativeName([x509.IPAddress(ipaddress.ip_address(host))]),critical=False).add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]),critical=False).sign(key,hashes.SHA256())
    write(prefix+"-key.pem",leafkey.private_bytes(serialization.Encoding.PEM,serialization.PrivateFormat.PKCS8,serialization.NoEncryption()))
    write(prefix+"-chain.pem",leaf.public_bytes(serialization.Encoding.PEM)+root.public_bytes(serialization.Encoding.PEM))
    write(prefix+"-leaf.der",leaf.public_bytes(serialization.Encoding.DER))
key,root=create()
write("root.pem",root.public_bytes(serialization.Encoding.PEM))
write("root.der",root.public_bytes(serialization.Encoding.DER))
_,bad=create()
write("untrusted-root.pem",bad.public_bytes(serialization.Encoding.PEM))
leaves("loopback",key,root,"127.0.0.1")
leaves("incorrect-san",key,root,"127.0.0.2")
leaves("synthetic-tailnet",key,root,"100.64.0.5")

leaves("renewed-tailnet",key,root,"100.64.0.5")
