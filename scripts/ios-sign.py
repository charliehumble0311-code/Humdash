#!/usr/bin/env python3
"""iPhone App Store signing for GitHub Actions, without a Mac or a registered device.

Uses the App Store Connect API key (the ASC_* secrets) to make a short-lived Apple Distribution
certificate and an App Store provisioning profile, installs them on the build machine and switches
the App target to manual signing. `ios-sign.py cleanup` revokes both again at the end of the run,
so old certificates never pile up (Apple allows only a few).

Standard library + the system openssl only.
"""
import base64, json, os, subprocess, sys, time, urllib.request, urllib.error, re, pathlib

KEY_ID = os.environ['KEY_ID']; ISSUER = os.environ['ISSUER']; KEY_FILE = os.environ['KEY_FILE']
TEAM = os.environ.get('TEAM', ''); BUNDLE = os.environ.get('BUNDLE', 'com.humdash.game')
TMP = pathlib.Path(os.environ.get('RUNNER_TEMP', '/tmp')) / 'sign'; TMP.mkdir(parents=True, exist_ok=True)
SSL = '/usr/bin/openssl' if os.path.exists('/usr/bin/openssl') else 'openssl'
KC = os.environ.get('KEYCHAIN', 'hd-build.keychain'); KCPW = 'hd-ci-keychain'


def b64u(b): return base64.urlsafe_b64encode(b).rstrip(b'=').decode()


def der_to_raw(sig):
    """ECDSA DER (SEQUENCE of two INTEGERs) -> 64-byte r||s, as JWT ES256 wants."""
    def read_int(b, i):
        assert b[i] == 2; n = b[i + 1]; v = b[i + 2:i + 2 + n]; return v.lstrip(b'\0').rjust(32, b'\0'), i + 2 + n
    i = 2 if sig[1] < 0x80 else 2 + (sig[1] & 0x7f)
    r, i = read_int(sig, i); s, _ = read_int(sig, i); return r + s


def token():
    now = int(time.time())
    head = b64u(json.dumps({'alg': 'ES256', 'kid': KEY_ID, 'typ': 'JWT'}).encode())
    body = b64u(json.dumps({'iss': ISSUER, 'iat': now, 'exp': now + 1100, 'aud': 'appstoreconnect-v1'}).encode())
    msg = (head + '.' + body).encode()
    sig = subprocess.run([SSL, 'dgst', '-sha256', '-sign', KEY_FILE], input=msg, capture_output=True, check=True).stdout
    return head + '.' + body + '.' + b64u(der_to_raw(sig))


def api(method, path, body=None, ok_missing=False):
    req = urllib.request.Request('https://api.appstoreconnect.apple.com' + path, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            t = r.read(); return json.loads(t) if t else {}
    except urllib.error.HTTPError as e:
        if ok_missing and e.code == 404: return {}
        detail = e.read().decode(errors='replace')
        print(f'::error::App Store Connect API {method} {path} failed ({e.code}): {detail[:800]}')
        if e.code in (401, 403):
            print('::error::Check the ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_P8 secrets, and that the key has Admin or App Manager access.')
        if e.code == 409 and 'certificates' in path:
            print('::error::Apple says there are too many distribution certificates. Revoke old ones at developer.apple.com > Certificates.')
        sys.exit(1)


def sh(*a, **k): return subprocess.run(list(a), check=True, **k)


def env_out(**kv):
    with open(os.environ.get('GITHUB_ENV', TMP / 'env'), 'a') as f:
        for k, v in kv.items(): f.write(f'{k}={v}\n')


def cleanup():
    for kind, var in (('profiles', 'PROFILE_ID'), ('certificates', 'CERT_ID')):
        i = os.environ.get(var)
        if i: api('DELETE', f'/v1/{kind}/{i}', ok_missing=True); print(f'removed {kind[:-1]} {i}')
    subprocess.run(['security', 'delete-keychain', KC], capture_output=True)


def main():
    # 1. private key + certificate request, then an Apple Distribution certificate for it
    key, csr = TMP / 'dist.key', TMP / 'dist.csr'
    sh(SSL, 'req', '-new', '-newkey', 'rsa:2048', '-nodes', '-keyout', str(key), '-out', str(csr), '-subj', '/CN=HumDash CI/O=HumDash/C=GB',
       capture_output=True)
    csr_b64 = ''.join(l for l in csr.read_text().splitlines() if not l.startswith('-----'))
    c = api('POST', '/v1/certificates', {'data': {'type': 'certificates', 'attributes': {'csrContent': csr_b64, 'certificateType': 'DISTRIBUTION'}}})['data']
    env_out(CERT_ID=c['id']); os.environ['CERT_ID'] = c['id']
    (TMP / 'dist.cer').write_bytes(base64.b64decode(c['attributes']['certificateContent']))
    sh(SSL, 'x509', '-inform', 'der', '-in', str(TMP / 'dist.cer'), '-out', str(TMP / 'dist.pem'))
    sh(SSL, 'pkcs12', '-export', '-inkey', str(key), '-in', str(TMP / 'dist.pem'), '-out', str(TMP / 'dist.p12'), '-passout', 'pass:hd')
    print('certificate', c['id'], c['attributes'].get('name'))

    # 2. a temporary keychain holding it (plus Apple's intermediate certificate)
    subprocess.run(['security', 'delete-keychain', KC], capture_output=True)
    sh('security', 'create-keychain', '-p', KCPW, KC)
    sh('security', 'set-keychain-settings', '-lut', '3600', KC)
    sh('security', 'unlock-keychain', '-p', KCPW, KC)
    try:
        wwdr = TMP / 'wwdr.cer'; urllib.request.urlretrieve('https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer', wwdr)
        subprocess.run(['security', 'import', str(wwdr), '-k', KC, '-T', '/usr/bin/codesign'], capture_output=True)
    except Exception as e: print('note: could not add the Apple intermediate certificate:', e)
    sh('security', 'import', str(TMP / 'dist.p12'), '-k', KC, '-P', 'hd', '-T', '/usr/bin/codesign', '-T', '/usr/bin/security')
    sh('security', 'set-key-partition-list', '-S', 'apple-tool:,apple:,codesign:', '-s', '-k', KCPW, KC, capture_output=True)
    cur = subprocess.run(['security', 'list-keychains', '-d', 'user'], capture_output=True, text=True).stdout.split()
    sh('security', 'list-keychains', '-d', 'user', '-s', KC, *[k.strip('"') for k in cur])

    # 3. an App Store provisioning profile for the app, with that certificate
    b = [x for x in api('GET', f'/v1/bundleIds?filter[identifier]={BUNDLE}&limit=50')['data'] if x['attributes']['identifier'] == BUNDLE]
    if not b:
        print(f'::error::The app ID {BUNDLE} is not registered. Add it at developer.apple.com > Identifiers.'); sys.exit(1)
    name = 'HumDash CI ' + os.environ.get('GITHUB_RUN_ID', str(int(time.time())))
    p = api('POST', '/v1/profiles', {'data': {'type': 'profiles', 'attributes': {'name': name, 'profileType': 'IOS_APP_STORE'},
            'relationships': {'bundleId': {'data': {'type': 'bundleIds', 'id': b[0]['id']}},
                              'certificates': {'data': [{'type': 'certificates', 'id': c['id']}]}}}})['data']
    uuid = p['attributes']['uuid']; env_out(PROFILE_ID=p['id'], PROFILE_UUID=uuid, PROFILE_NAME=name)
    data = base64.b64decode(p['attributes']['profileContent'])
    for d in ('Library/MobileDevice/Provisioning Profiles', 'Library/Developer/Xcode/UserData/Provisioning Profiles'):
        dd = pathlib.Path.home() / d; dd.mkdir(parents=True, exist_ok=True); (dd / f'{uuid}.mobileprovision').write_bytes(data)
    print('profile', p['id'], name, uuid)

    # 4. the App target's Release build signs manually with them (only that target: Swift packages must not get a profile)
    pj = pathlib.Path('ios/App/App.xcodeproj/project.pbxproj'); t = pj.read_text(); n = 0
    def fix(m):
        nonlocal n; blk = m.group(0)
        if f'PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE};' not in blk or 'name = Release;' not in blk: return blk
        n += 1
        return blk.replace('CODE_SIGN_STYLE = Automatic;', 'CODE_SIGN_STYLE = Manual;\n\t\t\t\tCODE_SIGN_IDENTITY = "Apple Distribution";\n'
                           f'\t\t\t\tDEVELOPMENT_TEAM = {TEAM};\n\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "{name}";')
    t = re.sub(r'/\* Release \*/ = \{\s*isa = XCBuildConfiguration;.*?name = Release;\s*\};', fix, t, flags=re.S)
    if n != 1: print('::error::Could not find the App target Release settings in project.pbxproj'); sys.exit(1)
    pj.write_text(t); print('App target set to manual signing')


if __name__ == '__main__':
    cleanup() if sys.argv[1:] == ['cleanup'] else main()
