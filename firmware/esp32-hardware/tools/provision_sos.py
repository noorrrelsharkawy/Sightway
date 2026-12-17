"""Local opt-in only. Does not connect to Telegram."""
from pathlib import Path
import getpass, json, os, re

def configure(path,ssid,password,token,contacts):
    if not 1<=len(ssid.encode())<=32 or not 8<=len(password.encode())<=63:
        raise ValueError('Check WPA credentials')
    if not re.fullmatch(r'[0-9]+:[a-zA-Z0-9_-]+',token):
        raise ValueError('Invalid bot token format')
    if not 1<=len(contacts)<=3 or len(set(contacts))!=len(contacts) or not all(re.fullmatch(r'-?[1-9][0-9]*',t) for t in contacts):
        raise ValueError('Use one to three unique numeric chat IDs')
    def quoted(v):
        return json.dumps(v,ensure_ascii=False)
    with open(path,'x',encoding='utf-8',opener=lambda p,f:os.open(p,f,0o600)) as f:
        f.write('#pragma once\nnamespace setup_sos {\n')
        for name,v in [('ssid',ssid),('pass',password),('token',token)]:
            f.write('static const char '+name+'[]='+quoted(v)+';\n')
        f.write('static const char* const chats[]={'+','.join(map(quoted,contacts))+'};\n}\n')
if __name__=='__main__':
    configure(Path(__file__).resolve().parents[1]/'stick/esp32_smart/SOS.local.h',
              input('Test SSID: '),getpass.getpass('WPA password: '),getpass.getpass('New Telegram test bot token: '),
              getpass.getpass('Consenting test chat IDs separated by spaces: ').split())
    print('Saved private profile. Only the explicit stick_sos build can use it.')
