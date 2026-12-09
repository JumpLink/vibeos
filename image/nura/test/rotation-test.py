#!/usr/bin/python3 -I
"""rotation-test.py: data/rotation/ without a phone: the udev rule adds ssc-accel to the sensors iio-sensor-proxy
3.9's own rule declares for the fastrpc-adsp device, the drop-in is exactly the one a 6T reboot validated (with the
rule) and passes systemd-analyze verify (apart from programs this host lacks), and nura-to-vibeos installs both for
the OnePlus 6T only. Reads and writes nothing outside a temporary directory."""
import os, re, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.realpath(__file__))
D = os.path.join(HERE, '..', 'data', 'rotation')
fails = []


def check(name, ok):
    print('  %s: %s' % ('ok' if ok else 'FAIL', name))
    if not ok:
        fails.append(name)


rules = open(os.path.join(D, '82-fajita-ssc-accel.rules')).read()
conf = open(os.path.join(D, '50-fajita-wait-dsp.conf')).read()
check('rule matches the fastrpc-adsp device and adds ssc-accel to 3.9\'s own sensors (the rule the 6T validated)',
      re.search(r'^SUBSYSTEM=="misc", KERNEL=="fastrpc-adsp\*", '
                r'ENV\{IIO_SENSOR_PROXY_TYPE\}\+="ssc-accel"$', rules, re.M) is not None)
check('drop-in is exactly the one the 6T reboot validated', conf ==
      '[Unit]\nAfter=hexagonrpcd.service\n[Service]\nExecStartPre=/bin/sleep 20\n'
      'Restart=on-success\nRestartSec=15\n')
if subprocess.run(['which', 'udevadm'], capture_output=True).returncode == 0:
    r = subprocess.run(['udevadm', 'verify', os.path.join(D, '82-fajita-ssc-accel.rules')],
                       capture_output=True, text=True, timeout=60)
    check('udevadm verify', r.returncode == 0)
    if r.returncode:
        print((r.stdout + r.stderr).strip())
else:
    print('  skip: udevadm not found')
if subprocess.run(['which', 'systemd-analyze'], capture_output=True).returncode == 0:
    with tempfile.TemporaryDirectory() as d:
        u = os.path.join(d, 'units')
        os.makedirs(os.path.join(u, 'iio-sensor-proxy.service.d'))
        # a stub for the unit from the system image: the drop-in is verified merged into it
        open(os.path.join(u, 'iio-sensor-proxy.service'), 'w').write(
            '[Unit]\nDescription=iio-sensor-proxy stub for verifying the drop-in\n\n[Service]\nExecStart=/bin/true\n')
        open(os.path.join(u, 'iio-sensor-proxy.service.d', '50-fajita-wait-dsp.conf'), 'w').write(conf)
        r = subprocess.run(['systemd-analyze', 'verify', 'iio-sensor-proxy.service'], capture_output=True, text=True,
                           timeout=60, env=dict(os.environ, SYSTEMD_UNIT_PATH=u))
        bad = [l for l in (r.stdout + r.stderr).splitlines()
               if l.strip() and not re.search(r'Command \S+ is not executable|No such file', l)]
        check('systemd-analyze verify', not bad)
        if bad:
            print('\n'.join(bad))
else:
    print('  skip: systemd-analyze not found')
src = open(os.path.join(HERE, '..', 'nura-to-vibeos')).read()
check('converter installs both files for the OnePlus 6T only',
      re.search(r"nura\.dev == 'oneplus-fajita'.*?'etc/udev/rules\.d/82-fajita-ssc-accel\.rules'.*?"
                r"'etc/systemd/system/iio-sensor-proxy\.service\.d/50-fajita-wait-dsp\.conf'", src, re.S) is not None)
print('all ok' if not fails else '%d failed' % len(fails))
sys.exit(1 if fails else 0)
