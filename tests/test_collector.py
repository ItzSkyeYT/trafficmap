"""Collector test against a sample /proc/net/nf_conntrack: directions, countries, local traffic, rates."""
import json, os, sys, tempfile, time, urllib.request, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
SAMPLE = """\
ipv4     2 tcp      6 431999 ESTABLISHED src=10.0.0.2 dst=140.82.121.4 sport=50000 dport=443 packets=10 bytes={gh_tx} src=140.82.121.4 dst=10.0.0.2 sport=443 dport=50000 packets=20 bytes={gh_rx} [ASSURED] mark=0 use=1
ipv4     2 udp      17 30 src=10.0.0.2 dst=8.8.4.4 sport=40000 dport=53 packets=5 bytes=200 src=8.8.4.4 dst=10.0.0.2 sport=53 dport=40000 packets=5 bytes=800 mark=0 use=1
ipv4     2 tcp      6 300 ESTABLISHED src=45.33.32.156 dst=10.0.0.2 sport=61000 dport=22 packets=9 bytes={in_rx} src=10.0.0.2 dst=45.33.32.156 sport=22 dport=61000 packets=9 bytes={in_tx} [ASSURED] mark=0 use=1
ipv4     2 tcp      6 300 ESTABLISHED src=10.0.0.2 dst=10.0.0.7 sport=50022 dport=22 packets=3 bytes={lan_tx} src=10.0.0.7 dst=10.0.0.2 sport=22 dport=50022 packets=3 bytes={lan_rx} [ASSURED] mark=0 use=1
ipv4     2 tcp      6 300 ESTABLISHED src=127.0.0.1 dst=127.0.0.1 sport=5000 dport=7356 packets=3 bytes=999999 src=127.0.0.1 dst=127.0.0.1 sport=7356 dport=5000 packets=3 bytes=999999 [ASSURED] mark=0 use=1
ipv6     10 tcp      6 300 ESTABLISHED src=2a01:cb00::1 dst=2a00:1450:4007:80f::200e sport=50100 dport=443 packets=3 bytes=100 src=2a00:1450:4007:80f::200e dst=2a01:cb00::1 sport=443 dport=50100 packets=3 bytes=400 [ASSURED] mark=0 use=1
"""

def write(path, **v):
    d = dict(gh_tx=1000, gh_rx=50000, in_rx=500, in_tx=2000, lan_tx=300, lan_rx=600); d.update(v)
    open(path, 'w').write(SAMPLE.format(**d))

def main():
    tmp = tempfile.mkdtemp()
    ct = os.path.join(tmp, 'nf_conntrack')
    write(ct)
    os.environ['TRAFFICMAP_CONNTRACK'] = ct
    import trafficmapd as T
    c = T.Collector()
    first = c.sample()
    assert all(x['rx_bps'] == 0 and x['tx_bps'] == 0 for x in first['countries']), 'first sample is the baseline, no burst'
    write(ct, gh_rx=50000 + 3_000_000, gh_tx=1000 + 20_000, in_rx=500 + 1000, in_tx=2000 + 9000, lan_rx=600 + 4000)
    time.sleep(1.05)
    s = c.sample()
    by = {x['cc']: x for x in s['countries']}
    print(json.dumps(s, indent=1)[:900])
    assert s['home']['cc'] == 'FR', s['home']
    assert by['DE']['rx_bps'] > 2_000_000 and by['DE']['tx_bps'] > 10_000, 'GitHub, Frankfurt: download from DE'
    assert by['US']['tx_bps'] > 5000 and by['US']['rx_bps'] > 500, 'inbound ssh from the US: we SEND the replies'
    assert s['local']['rx_bps'] > 2000 and s['local']['connections'] == 1, 'a machine on the LAN is local, not a country'
    assert 999999 not in [x[k] for x in s['countries'] + [s['local']] for k in ('rx', 'tx')], 'loopback ignored'
    assert s['total']['rx_bps'] == sum(x['rx_bps'] for x in s['countries'])
    assert s['countries'][0]['cc'] == 'DE', 'busiest first'
    # the HTTP side, run by hand on the real port with the sample table
    p = subprocess.Popen([sys.executable, '-I', os.path.join(os.path.dirname(HERE), 'trafficmapd.py')], env=dict(os.environ))
    try:
        for _ in range(50):
            try:
                body = urllib.request.urlopen('http://127.0.0.1:7356/flows', timeout=1).read()
                break
            except OSError:
                time.sleep(0.1)
        data = json.loads(body)
        assert data['home']['cc'] == 'FR' and {'countries', 'local', 'total'} <= set(data)
    finally:
        p.terminate(); p.wait(5)
    print('collector test ok')

main()
