"""Provision the ESP32-CAM locally. Run with a private, reserved Wi-Fi IPv4."""
import argparse
import getpass
import ipaddress
import json
import os
from datetime import datetime, timedelta, timezone
from pathlib import Path
import secrets
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID, ExtendedKeyUsageOID

def private_file(path, text):
    with open(path,'x',encoding='utf-8',opener=lambda p,f:os.open(p,f,0o600)) as f:
        f.write(text)

def issue(ip, ssid, password, folder, target):
    address=ipaddress.IPv4Address(ip)
    if not address.is_private or address.is_loopback or address.is_unspecified or address.is_link_local:
        raise ValueError("Use the camera's reserved private IPv4 address.")
    if not 1<=len(ssid.encode())<=32 or not 8<=len(password.encode())<=63:
        raise ValueError('Check SSID and WPA credentials')
    if target.exists() or folder.exists():
        raise FileExistsError('Choose a fresh credentials directory and back up the current local header first.')
    folder.mkdir(mode=0o700,parents=True)
    root_key=ec.generate_private_key(ec.SECP256R1())
    key=ec.generate_private_key(ec.SECP256R1())
    root=x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,'Sightway private bench CA')])
    identity=x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,'Sightway camera')])
    now=datetime.now(timezone.utc)
    def builder(subject,k):
        return (x509.CertificateBuilder().subject_name(subject).issuer_name(root)
                .public_key(k.public_key()).serial_number(x509.random_serial_number())
                .add_extension(x509.SubjectKeyIdentifier.from_public_key(k.public_key()),critical=False)
                .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(root_key.public_key()),critical=False)
                .not_valid_before(now-timedelta(minutes=5)).not_valid_after(now+timedelta(days=365)))
    ca=(builder(root,root_key).add_extension(x509.BasicConstraints(ca=True,path_length=0),critical=True)
        .add_extension(x509.KeyUsage(False,False,False,False,False,True,True,None,None),critical=True)
        .sign(root_key,hashes.SHA256()))
    cert=(builder(identity,key).add_extension(x509.BasicConstraints(ca=False,path_length=None),critical=True)
          .add_extension(x509.KeyUsage(True,False,False,False,False,False,False,None,None),critical=True)
          .add_extension(x509.SubjectAlternativeName([x509.IPAddress(address)]),critical=False)
          .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]),critical=False)
          .sign(root_key,hashes.SHA256()))
    pem=serialization.Encoding.PEM
    token=secrets.token_hex(32)
    # Only this camera gets the server key. The CA signing key is not stored.
    config=dict(ssid=ssid,passphrase=password,token=token,
                certificate=cert.public_bytes(pem).decode(),
                key=key.private_bytes(pem,serialization.PrivateFormat.TraditionalOpenSSL,serialization.NoEncryption()).decode())
    config['pass']=config.pop('passphrase')
    body=''.join('static const char '+name+'[]='+json.dumps(value,ensure_ascii=False)+';\n'
                 for name,value in config.items())
    private_file(folder/'ca.pem',ca.public_bytes(pem).decode())
    private_file(folder/'request.header','Authorization: Bearer '+token+'\n')
    private_file(target,'#pragma once\nnamespace setup_cam {\n'+body+'}\n')

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('ip')
    parser.add_argument('--private-dir',type=Path,default=Path.home()/'.sightway-camera')
    args=parser.parse_args()
    issue(args.ip,input('Test network SSID: '),getpass.getpass('WPA password: '),
          args.private_dir,Path(__file__).resolve().parents[1]/'camera/esp32_cam/Camera.local.h')
    print('Created private camera configuration. Do not commit or share private files or firmware.')
