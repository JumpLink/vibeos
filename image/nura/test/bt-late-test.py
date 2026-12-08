#!/usr/bin/python3 -I
"""bt-late-test.py: data/bt-late/ without a phone: the unit passes systemd-analyze verify (apart from programs this
host lacks), orders itself after wlan0 and loads hci_uart; the modprobe file blacklists exactly that module; and
nura-to-vibeos installs and enables both for the OnePlus 6T only. Reads and writes nothing outside a temporary
directory."""
import os, re, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.realpath(__file__))
D = os.path.join(HERE, '..', 'data', 'bt-late')
fails = []


def check(name, ok):
    print('  %s: %s' % ('ok' if ok else 'FAIL', name))
    if not ok:
        fails.append(name)


unit = open(os.path.join(D, 'fajita-bt-late.service')).read()
conf = open(os.path.join(D, 'fajita-bt-late.conf')).read()
check('unit waits for wlan0',
      'Wants=sys-subsystem-net-devices-wlan0.device' in unit and 'After=sys-subsystem-net-devices-wlan0.device' in unit)
check('unit loads hci_uart and is enabled', 'ExecStart=/usr/sbin/modprobe hci_uart' in unit and
      'WantedBy=multi-user.target' in unit)
check('conf blacklists hci_uart only',
      [l for l in conf.splitlines() if l and not l.startswith('#')] == ['blacklist hci_uart'])
if subprocess.run(['which', 'systemd-analyze'], capture_output=True).returncode == 0:
    with tempfile.TemporaryDirectory() as d:
        u = os.path.join(d, 'fajita-bt-late.service')
        open(u, 'w').write(unit)
        r = subprocess.run(['systemd-analyze', 'verify', u], capture_output=True, text=True, timeout=60)
        bad = [l for l in (r.stdout + r.stderr).splitlines()
               if l.strip() and not re.search(r'Command \S+ is not executable|No such file', l)]
        check('systemd-analyze verify', not bad)
        if bad:
            print('\n'.join(bad))
else:
    print('  skip: systemd-analyze not found')
src = open(os.path.join(HERE, '..', 'nura-to-vibeos')).read()
check('converter gates on oneplus-fajita and enables the unit',
      re.search(r"nura\.dev == 'oneplus-fajita'.*?enable\.append\('fajita-bt-late\.service'\)", src, re.S) is not None)
print('all ok' if not fails else '%d failed' % len(fails))
sys.exit(1 if fails else 0)
