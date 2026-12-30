"""Elke bewaarde instelling hoort in de reservekopie, of staat hier met reden."""
import glob, re, sys
code = {f: open(f).read() for f in glob.glob('HomeHub/*/*.swift')}
backup = code['HomeHub/App/SettingsBackup.swift'] + code['HomeHub/App/NewSettings.swift']
skip = {'embeddedTailscale': 'Tailscale blijft per toestel', 'paperRect': 'printer', 'printableRect': 'printer', 'service': 'sleutelhanger', 'AHList.key': 'staat erin als ahList'}
found = set()
for f, s in code.items():
    if f.endswith('SettingsBackup.swift'): continue
    found |= set(re.findall(r'@AppStorage\(("[A-Za-z]+"|[A-Za-z]+\.[A-Za-z]+)', s)) | set(re.findall(r'UserDefaults\.standard\.(?:string|bool|integer|double|object|data|stringArray)\(forKey: ("[A-Za-z]+")', s))
missing = sorted(k for k in found if k not in backup and k.strip('"') not in skip and k.strip('"') not in backup)
print('Alle instellingen gaan mee' if not missing else 'Ontbreekt in de reservekopie: ' + ', '.join(missing)); sys.exit(bool(missing))
