"""First-run setup of the throwaway local Emby server: admin user, two libraries without internet metadata."""
import json
import secrets
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

base = 'http://127.0.0.1:8096/emby'
media = Path(sys.argv[1])
session_file = Path(sys.argv[2])
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
AUTH = 'Emby Client="search-test", Device="script", DeviceId="search-test-script", Version="1.0"'


def call(method, path, body=None, token=None, query=None):
    url = base + path + ('?' + urllib.parse.urlencode(query) if query else '')
    headers = {'X-Emby-Authorization': AUTH, 'Accept': 'application/json'}
    if token:
        headers['X-Emby-Token'] = token
    data = None
    if body is not None:
        data = json.dumps(body).encode('utf-8')
        headers['Content-Type'] = 'application/json'
    request = urllib.request.Request(url, data=data, method=method, headers=headers)
    with opener.open(request, timeout=60) as response:
        text = response.read().decode('utf-8')
        return json.loads(text) if text.strip().startswith(('{', '[')) else text


for _ in range(90):
    try:
        info = call('GET', '/System/Info/Public')
        break
    except (urllib.error.URLError, ConnectionError, OSError):
        time.sleep(1)
else:
    sys.exit('server did not start')
print('server', info.get('Version'), info.get('Id'))

if session_file.exists():
    session = json.loads(session_file.read_text(encoding='utf-8'))
else:
    session = {'name': 'tester', 'password': secrets.token_urlsafe(9)}
    call('POST', '/Startup/Configuration', {'UICulture': 'zh-CN', 'MetadataCountryCode': 'CN', 'PreferredMetadataLanguage': 'zh'})
    call('POST', '/Startup/User', {'Name': session['name'], 'Password': session['password']})
    call('POST', '/Startup/RemoteAccess', {'EnableRemoteAccess': False, 'EnableAutomaticPortMapping': False})
    call('POST', '/Startup/Complete')
    result = call('POST', '/Users/AuthenticateByName', {'Username': session['name'], 'Pw': session['password']})
    session.update(token=result['AccessToken'], userId=result['User']['Id'], serverId=result['ServerId'])
    session_file.write_text(json.dumps(session), encoding='utf-8')
    print('user created')

token = session['token']
existing = {folder['Name'] for folder in call('GET', '/Library/VirtualFolders', token=token)}
for name, kind, folder, types in (('电影', 'movies', 'Movies', ['Movie']), ('剧集', 'tvshows', 'TV', ['Series', 'Season', 'Episode'])):
    if name in existing:
        continue
    options = {
        'PathInfos': [{'Path': str(media / folder)}],
        'EnableRealtimeMonitor': False, 'EnableInternetProviders': False, 'DownloadImagesInAdvance': False,
        'ExtractChapterImagesDuringLibraryScan': False, 'EnableChapterImageExtraction': False, 'EnableMarkerDetection': False,
        'ImportCollections': False, 'SaveLocalMetadata': False, 'MetadataSavers': [],
        'TypeOptions': [{'Type': item, 'MetadataFetchers': [], 'MetadataFetcherOrder': [], 'ImageFetchers': [], 'ImageFetcherOrder': []} for item in types],
    }
    call('POST', '/Library/VirtualFolders', {'LibraryOptions': options}, token=token,
         query={'name': name, 'collectionType': kind, 'refreshLibrary': 'false', 'paths': str(media / folder)})
    print('library added', name)
call('POST', '/Library/Refresh', token=token)
print('scan started')
