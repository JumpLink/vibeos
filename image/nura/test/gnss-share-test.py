#!/usr/bin/python3 -I
"""gnss-share-test.py: the gnss column of devices.txt in nura-to-vibeos (table: gnss share): read per phone (the
OnePlus 6T only, so far), and gnss_share_dropins() writes the systemd drop-in, the mm-driver config and the
geoclue override into a payload root, a second time without change. Imports the script; writes only into a
temporary directory."""
import importlib.machinery, importlib.util, os, sys, tempfile

p = os.path.join(os.path.dirname(os.path.realpath(__file__)), '..', 'nura-to-vibeos')
spec = importlib.util.spec_from_loader('nura_to_vibeos', importlib.machinery.SourceFileLoader('nura_to_vibeos', p))
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
fails = []


def check(name, got, want):
    good = got == want
    print('  %s: %s: %r' % ('ok' if good else 'FAIL', name, got))
    if not good:
        fails.append(name)


check('fajita: gnss share', m.device_row('oneplus-fajita')['gnss'], True)
check('enchilada: no gnss share', m.device_row('oneplus-enchilada')['gnss'], False)

DROP = 'etc/systemd/system/gnss-share.service.d/50-vibeos-fajita.conf'
CONF = 'usr/share/vibeos-device/gnss-share-fajita.conf'
GEO = 'etc/geoclue/conf.d/60-gnss-share-fajita.conf'

with tempfile.TemporaryDirectory() as P:
    for run in ('first run', 'second run, unchanged'):
        m.gnss_share_dropins(P)
        drop = open(os.path.join(P, DROP)).read()
        check('%s: drop-in clears and resets ExecStart' % run,
              ('ExecStart=\n' in drop, 'ExecStart=/usr/bin/gnss-share -c /usr/share/vibeos-device/gnss-share-fajita.conf\n' in drop),
              (True, True))
        conf = open(os.path.join(P, CONF)).read()
        check('%s: our config sets device_driver=mm' % run, 'device_driver="mm"' in conf, True)
        geo = open(os.path.join(P, GEO)).read()
        check('%s: geoclue override' % run,
              ('[network-nmea]' in geo, 'enable=true' in geo, '[modem-gps]' in geo, 'enable=false' in geo),
              (True, True, True, True))

print('all ok' if not fails else '%d failed' % len(fails))
sys.exit(1 if fails else 0)
