"""Read signed archives locally. Never print signing values or put them in source."""
import argparse
import json
import plistlib
import re
import subprocess
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def device_info(*command):
    result = subprocess.run(['xcrun', 'devicectl', *command, '--timeout', '12', '--json-output', '-'],
                            capture_output=True)
    require(result.returncode == 0, 'Device query failed. Check the connection and unlock the iPhone.')
    return json.loads(result.stdout)['result']


def installed_group(bundle):
    # A development profile can allow several groups. Only the group actually
    # selected by the installed app identifies the container to keep.
    devices = device_info('list', 'devices')['devices']
    phones = []
    for device in devices:
        connection = device.get('connectionProperties', {})
        hardware = device.get('hardwareProperties', {})
        if (connection.get('tunnelState') == 'connected'
                and connection.get('transportType') in ('localNetwork', 'wired', 'usb')
                and hardware.get('productType', '').lower().startswith('iphone')):
            phones.append(device['identifier'])
    require(len(phones) == 1, 'Connect exactly one physical iPhone with the previous app installed.')
    apps = device_info('device', 'info', 'apps', '--device', phones[0], '--bundle-id', bundle,
                       '--include-default-apps', '--include-app-group-identifiers')['apps']
    require(len(apps) == 1 and apps[0].get('bundleIdentifier') == bundle,
            'The previous app could not be identified on the phone.')
    groups = apps[0].get('appGroupIdentifiers') or []
    require(len(groups) == 1 and re.fullmatch(r'group\.[A-Za-z0-9.-]+', groups[0]),
            'No unique installed app group. Do not install until the data location is known.')
    return groups[0]


def identity(archive, check_runtime=False):
    root = archive / 'Products/Applications/CourseMate.app' if archive.suffix == '.xcarchive' else archive
    watch = root / 'Watch/CourseMateWatch.app'
    result = {}
    app_ids = {}
    for name, path in [('CM_PHONE', root), ('CM_WIDGET', root / 'PlugIns/CourseWidget.appex'),
                       ('CM_WATCH', watch), ('CM_WATCH_WIDGET', watch / 'PlugIns/WatchCourseWidget.appex')]:
        info = plistlib.loads((path / 'Info.plist').read_bytes())
        bundle = info['CFBundleIdentifier']
        signed = subprocess.run(['codesign', '-d', '--entitlements', '-', str(path)],
                                capture_output=True, check=True).stdout
        if signed.startswith(b'[Dict]'):
            fields = {block.splitlines()[0].strip(): re.findall(r'\[String\] (.*)', block)
                      for block in signed.decode().split('[Key] ')[1:]}
        else:
            fields = {k: v if isinstance(v, list) else [v] for k, v in plistlib.loads(signed).items()}
        group, = fields['com.apple.security.application-groups']
        team, = fields['com.apple.developer.team-identifier']
        app_id, = fields['application-identifier']
        require(app_id.partition('.')[2] == bundle, f'{name} application-identifier mismatch')
        require(result.setdefault('CM_GROUP', group) == group, f'{name} group mismatch')
        require(result.setdefault('DEVELOPMENT_TEAM', team) == team, f'{name} team mismatch')
        if name == 'CM_WATCH':
            require(info['WKCompanionAppBundleIdentifier'] == result['CM_PHONE'], 'Companion mismatch')
        if check_runtime:
            require(info.get('CourseMateAppGroup') == group, f'{name} runtime group mismatch')
        result[name] = bundle
        app_ids[name] = app_id
    require(all(re.fullmatch(r'[A-Za-z0-9.-]+', value) for value in result.values()), 'Invalid config')
    return result, app_ids


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('previous', type=Path)
    parser.add_argument('--use-connected-iphone', action='store_true',
                        help='Use the installed app group from one connected iPhone, retaining the archive IDs and team.')
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--configure', action='store_true')
    mode.add_argument('--verify', type=Path)
    args = parser.parse_args()
    baseline = identity(args.previous)
    if args.use_connected_iphone:
        phone_group = installed_group(baseline[0]['CM_PHONE'])
        if phone_group != baseline[0]['CM_GROUP']:
            print('The installed app group differs from the archive. Using the installed group.')
        baseline[0]['CM_GROUP'] = phone_group
    if args.configure:
        local = Path(__file__).resolve().parents[1] / 'Config/Local.xcconfig'
        with local.open('x') as file:
            local.chmod(0o600)
            for key, value in baseline[0].items():
                file.write(f'{key} = {value}\n')
        print('Created local signing settings for four targets.')
    else:
        require(identity(args.verify, check_runtime=True) == baseline,
                'Signing identity or application group changed. Do not install.')
        print('Four signing identities, shared group, runtime settings and pairing match.')
