#!/usr/bin/env python3
"""Isolated fixtures; loopback by default, optional LAN binding for device tests."""
import argparse,http.server,json,socketserver,struct,subprocess,threading,time,urllib.parse
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser();parser.add_argument('--port',type=int,default=18768);parser.add_argument('--host',default='127.0.0.1');parser.add_argument('--media',type=Path,required=True);args=parser.parse_args()
lifecycle_started=threading.Event()
# Prefixes that accept connections and never answer: an address that does not
# respond, like the home network's address away from home (issue #42).
silent=set()
# What the web page of a selection- server is from now on: 200 is a page with nothing in it, as servers send
# that answer their interface only, any other number that error. And how often each was asked for anything.
pages={'selection-empty':200,'selection-denied':403,'selection-gone':410,'selection-locked':401,'selection-broken':502}
asked={}
SEARCH_WORKS=[{'Id':id,'Type':kind,'Name':name,**({'OriginalTitle':original} if original else {})} for id,kind,name,original in [
    ('1','Series','进击的巨人','進撃の巨人'),('2','Movie','进击的巨人 剧场版 前篇',''),('3','Movie','长安三万里',''),
    ('4','Series','長安十二時辰',''),('9','Movie','巨人',''),('17','Series','反叛的鲁路修',''),
    # Holds a j, a d and an r: found by letters searched one by one, which they must not be.
    ('20','Movie','Jurassic World Dominion','')]]
# The version the fixture pages' servers report. Their code is in inline scripts,
# which serverSkinFilter.js removes from the pages of Emby 4.8 to 4.10 (a stock
# page there has only an import map and apploader.js): these pages stand in for
# the web client, not for a skin, so their server is an Emby the filter leaves
# alone. The filter itself has the skin pages below.
PAGE_VERSION='4.7.14.0'
# Servers for the skin filter: version, product, and whether the page carries a skin's tags.
SKINS={'skin49':('4.9.1.80','Emby Server',True),'skinstock':('4.9.1.80','Emby Server',False),
       'skin411':('4.11.0.0','Emby Server',True),
       # Codex, stage 5: Emby 4.10, whose deferred apploader.js adds the web client's own tags.
       'skin410':('4.10.2.0','Emby Server',True),'stock410':('4.10.2.0','Emby Server',False),'skinjf':('10.11.11','Jellyfin Server',True)}
# The libraries of the anime index cases, made up by the script the shared wall test uses (needs node).
wall_cache=[]
def wall_data():
    if not wall_cache:
        script="const c=require(process.argv[1]);process.stdout.write('window.WALL_DATA='+JSON.stringify({...c.fixture(),zone:c.ZONE})+';')"
        wall_cache.append(subprocess.run(['node','-e',script,str(ROOT/'tools/anime_index_cases.cjs')],check=True,capture_output=True).stdout)
    return wall_cache[0]
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith(('/silence/','/unsilence/')):
            name=self.path.split('/')[2]
            (silent.add if self.path.startswith('/silence/') else silent.discard)(name)
            data=b'{}';mime='application/json'
        elif self.path.startswith('/page/'):
            _,_,name,status=self.path.split('/')
            if status=='0':pages.pop(name,None)
            else:pages[name]=int(status)
            data=b'{}';mime='application/json'
        elif self.path.startswith('/asked/'):
            data=str(asked.get(self.path.split('/')[2],0)).encode();mime='text/plain'
        elif self.path.split('/')[1] in silent:
            time.sleep(30);return
        elif self.path == '/selection-hold.png':
            time.sleep(8);data=b'';mime='image/png'
        elif self.path.startswith('/selection-') and self.path.endswith('/System/Info/Public'):
            server=self.path.split('/')[1];asked[server]=asked.get(server,0)+1
            data=json.dumps({'Id':server,'Version':'10.11.11',**({'ServerName':'命名夹具'} if server=='selection-named' else {})}).encode();mime='application/json'
        elif self.path.startswith('/selection-') and '/web/index.html' in self.path:
            server=self.path.split('/')[1];asked[server]=asked.get(server,0)+1;page=pages.get(server)
            if page not in (None,200):
                self.send_error(page);return
            if self.path.startswith('/selection-disconnected/'):
                self.connection.shutdown(2);self.connection.close();return
            data=b'' if page==200 else (ROOT/'Tests/fixtures/server-selection.html').read_bytes();mime='text/html; charset=utf-8'
        elif self.path=='/lifecycle/slow/System/Info/Public':
            lifecycle_started.set();time.sleep(3)
            data=json.dumps({'Id':'delayed-fixture','Version':PAGE_VERSION}).encode();mime='application/json'
        elif self.path=='/lifecycle/started':
            data=json.dumps({'started':lifecycle_started.is_set()}).encode();mime='application/json'
        elif self.path.startswith('/api/v2/search/anime'):
            data=json.dumps({'success':True,'animes':[{'type':'tvseries','bangumiId':'123','animeTitle':'弹幕验收作品'}]}).encode();mime='application/json'
        elif self.path.startswith('/api/v2/bangumi/123'):
            data=json.dumps({'success':True,'bangumi':{'episodes':[{'episodeId':1230001,'episodeNumber':'1','episodeTitle':'第1话 开始'}]}}).encode();mime='application/json'
        elif self.path.startswith('/api/v2/comment/1230001'):
            data=json.dumps({'success':True,'comments':[{'p':'0,1,16777215','m':'滚动弹幕验收'},{'p':'1,5,16776960','m':'顶部弹幕验收'},{'p':'1,4,65280','m':'底部弹幕验收'}]},ensure_ascii=False).encode();mime='application/json'
        elif self.path.startswith(('/edge/System/Info/Public','/edgebright/System/Info/Public','/edgeprobe/System/Info/Public','/edgeswitch/System/Info/Public','/edgeswitchslow/System/Info/Public','/edgebanner/System/Info/Public','/edgebannerfix/System/Info/Public')):
            data=json.dumps({'Id':'edge-fixture','Version':PAGE_VERSION}).encode();mime='application/json'
        elif self.path.startswith('/bright-art.svg'):
            # A pale sky with a white cloud: the worst case for white text.
            data=b'<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="900"><defs><linearGradient id="s" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#cfe8ff"/><stop offset="1" stop-color="#fdfdf8"/></linearGradient></defs><rect width="1600" height="900" fill="url(#s)"/><ellipse cx="420" cy="620" rx="380" ry="150" fill="#fff"/><ellipse cx="1180" cy="300" rx="300" ry="110" fill="#fff"/></svg>';mime='image/svg+xml'
        elif self.path.startswith(('/edge/web/index.html','/edgebright/web/index.html','/edgeprobe/web/index.html','/edgeswitch/web/index.html','/edgeswitchslow/web/index.html','/edgebanner/web/index.html','/edgebannerfix/web/index.html')):
            # The real home on a made-up library, measured against the app's back strip.
            data=(ROOT/'Tests/fixtures/gallery.html').read_bytes();mime='text/html; charset=utf-8'
        elif self.path.startswith('/tour/System/Info/Public'):
            data=json.dumps({'Id':'tour-fixture','Version':PAGE_VERSION}).encode();mime='application/json'
        elif self.path.startswith('/tour/web/index.html'):
            # The home and item pages the first-run usage tour explains.
            data=(ROOT/'Tests/fixtures/tour.html').read_bytes();mime='text/html; charset=utf-8'
        elif self.path.startswith('/slowstart/System/Info/Public'):
            data=json.dumps({'Id':'slow-fixture','Version':PAGE_VERSION}).encode();mime='application/json'
        elif self.path.startswith('/slowstart/web/index.html'):
            data=(ROOT/'Tests/fixtures/slow.html').read_bytes();mime='text/html; charset=utf-8'
        elif self.path.startswith('/slowstart/dead.mp4'):
            # Takes the request and sends nothing: mpv gives up after 60 seconds.
            time.sleep(200);return
        elif self.path.startswith('/slowstart/drip.mp4'):
            # A byte a second keeps mpv waiting; the page's question gets no answer, so the page must end it.
            if self.headers.get('Range','')=='bytes=0-65535':time.sleep(60);return
            self.send_response(200);self.send_header('Content-Type','video/mp4');self.send_header('Content-Length','9000000');self.end_headers()
            try:
                for n in range(200):self.wfile.write(b'\0');self.wfile.flush();time.sleep(1)
            except (BrokenPipeError,ConnectionResetError):pass
            return
        elif self.path.startswith(('/slowstart/slow.mp4','/slowstart/quick.mp4','/slowstart/late.mp4')):
            data=args.media.read_bytes();mime='video/mp4'
        elif self.path.startswith('/settings/System/Info/Public'):
            data=json.dumps({'Id':'settings-fixture','Version':PAGE_VERSION}).encode();mime='application/json'
        elif self.path.startswith('/settings/web/index.html'):
            # The client's settings window with a made-up Emby account's options.
            data=(ROOT/'Tests/fixtures/settings.html').read_bytes();mime='text/html; charset=utf-8'
        elif self.path.startswith('/search/System/Info/Public'):
            data=json.dumps({'Id':'search-fixture','Version':PAGE_VERSION}).encode();mime='application/json'
        elif self.path.startswith('/search/web/index.html'):
            # The library search with the connection an Emby page would hand it.
            data=(ROOT/'Tests/fixtures/search.html').read_bytes();mime='text/html; charset=utf-8'
        elif self.path.startswith('/search/emby/Users/user/Items'):
            # Emby as far as the search needs it: a title is found from its start only.
            query={name:values[-1] for name,values in urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query).items()}
            works=SEARCH_WORKS
            if query.get('Ids'):works=[work for id in query['Ids'].split(',') for work in SEARCH_WORKS if work['Id']==id]
            if query.get('IncludeItemTypes'):works=[work for work in works if work['Type'] in query['IncludeItemTypes'].split(',')]
            if query.get('SearchTerm'):works=[work for work in works if work['Name'].startswith(query['SearchTerm'])]
            if query.get('MinDateLastSaved'):works=[]
            start=int(query.get('StartIndex','0'));limit=int(query.get('Limit','100'))
            data=json.dumps({'Items':works[start:start+limit],'TotalRecordCount':len(works)},ensure_ascii=False).encode();mime='application/json'
        elif self.path.startswith('/wall/System/Info/Public'):
            data=json.dumps({'Id':'wall-fixture','Version':PAGE_VERSION}).encode();mime='application/json'
        elif self.path.startswith('/wall/web/index.html'):
            # The anime wall around the made-up Emby of tests/fixtures/anime_wall_page.js.
            data=(ROOT/'Tests/fixtures/wall.html').read_bytes();mime='text/html; charset=utf-8'
        elif self.path.startswith('/wall/web/data.js'):
            data=wall_data();mime='text/javascript; charset=utf-8'
        elif self.path.startswith('/wall/web/fixture.js'):
            data=(ROOT.parent/'tests/fixtures/anime_wall_page.js').read_bytes();mime='text/javascript; charset=utf-8'
        elif self.path.startswith('/community/v1/anime/images/'):
            # The cover of a show the library does not hold; the page asks its own address for it.
            data=b'<svg xmlns="http://www.w3.org/2000/svg" width="200" height="300"><rect width="200" height="300" fill="#556"/></svg>';mime='image/svg+xml'
        elif self.path.split('/')[1] in SKINS:
            # serverSkinFilter (native/serverSkinFilter.js): pages of the Emby
            # versions it knows, with and without a skin's tags, and of servers it leaves alone.
            prefix=self.path.split('/')[1];version,product,extra=SKINS[prefix];rest=self.path.split('?')[0][len(prefix)+1:]
            if rest=='/System/Info/Public':
                data=json.dumps({'Id':prefix+'-fixture','Version':version,'ProductName':product,'ServerName':'皮肤夹具'}).encode();mime='application/json'
            elif rest=='/web/apploader.js':
                data=(ROOT/'Tests/fixtures/skin-apploader.js').read_bytes();mime='text/javascript; charset=utf-8'
            elif rest=='/web/mod/mod.js':
                data=b'window.tigerestSkinMod=(window.tigerestSkinMod||0)+1;';mime='text/javascript; charset=utf-8'
            elif rest=='/web/mod/mod.css':
                data=b'#skin-probe{color:rgb(255,0,0)}';mime='text/css; charset=utf-8'
            # The web client's own tags, added by apploader.js after the page is parsed
            # (Tests/fixtures/skin-apploader.js): the filter must leave them.
            elif rest=='/web/css/site.css':
                data=b'#app-probe{color:rgb(0,160,0)}';mime='text/css; charset=utf-8'
            elif rest=='/web/modules/app.js':
                data=b'window.tigerestAppScript=(window.tigerestAppScript||0)+1;';mime='text/javascript; charset=utf-8'
            elif rest=='/web/modules/appmodule.js':
                data=b'window.tigerestAppModule=(window.tigerestAppModule||0)+1;';mime='text/javascript; charset=utf-8'
            elif rest=='/web/modules/itemdetails.js':
                data=b'window.tigerestAppDetail=(window.tigerestAppDetail||0)+1;';mime='text/javascript; charset=utf-8'
            elif rest in ('/web/','/web/index.html'):
                tags='<link rel="stylesheet" href="mod/mod.css">\n    <script src="mod/mod.js"></script>' if extra else ''
                data=(ROOT/'Tests/fixtures/skin.html').read_text().replace('<!--EXTRA-->',tags).encode();mime='text/html; charset=utf-8'
            else:
                self.send_error(404);return
        elif self.path.startswith('/sub/System/Info/Public'):
            data=json.dumps({'Id':'fixture','Version':PAGE_VERSION}).encode();mime='application/json'
        elif self.path.startswith('/sub/web/index.html'):
            if 'bridge-reopened=1' not in self.path:lifecycle_started.clear()
            data=(ROOT/'Tests/fixtures/index.html').read_bytes();mime='text/html; charset=utf-8'
        elif self.path.startswith('/detail-art.png'):
            # A detail page's backdrop: one of the bundled home pictures.
            data=(ROOT.parent/'native/home-art/series.png').read_bytes();mime='image/png'
        elif self.path in ('/fixture.srt','/late.srt'):
            if self.path=='/late.srt':time.sleep(5)
            # An external subtitle for the clip, chosen as an Emby page chooses one (sid "#,<address>").
            data='\n'.join(f'{n+1}\n00:00:{n*4:02d},000 --> 00:00:{n*4+3:02d},500\n夹具字幕 {n+1}\n' for n in range(15)).encode();mime='application/x-subrip; charset=utf-8'
        elif self.path=='/song.wav':
            # 6 seconds of silence; 48 kHz, 16 bits, stereo.
            size=6*192000;data=b'RIFF'+struct.pack('<I4s4sIHHIIHH4sI',36+size,b'WAVE',b'fmt ',16,1,2,48000,192000,4,16,b'data',size)+bytes(size);mime='audio/wav'
        elif self.path.split('?')[0]=='/fixture.mp4':
            data=args.media.read_bytes();mime='video/mp4'
        else:
            self.send_error(404);return
        start=0;end=len(data)-1;code=200
        raw=self.headers.get('Range','')
        if raw.startswith('bytes='):
            fields=raw[6:].split('-',1)
            try:start=int(fields[0]);end=int(fields[1]) if fields[1] else end
            except ValueError:self.send_error(400);return
            if start>=len(data):self.send_response(416);self.send_header('Content-Range',f'bytes */{len(data)}');self.end_headers();return
            code=206;end=min(end,len(data)-1)
        self.send_response(code);self.send_header('Content-Type',mime);self.send_header('ETag','"fixture-v1"');self.send_header('Accept-Ranges','bytes');self.send_header('Content-Length',str(end-start+1))
        if code==206:self.send_header('Content-Range',f'bytes {start}-{end}/{len(data)}')
        self.end_headers()
        try:
            # A slow line: the player gets the file's first bytes over 95 seconds. The page's own
            # question for the first 64 KB (mpvVideoPlayer.js) is answered at once.
            if self.path.startswith('/slowstart/slow.mp4') and start==0 and end!=65535:
                for n in range(95):self.wfile.write(data[n*8:n*8+8]);self.wfile.flush();time.sleep(1)
                start=95*8
            if self.path.startswith('/slowstart/late.mp4') and end!=65535:
                # The first half comes at once and the rest at a sixth of the film's pace (it is 12 seconds long). The
                # player asks for the start, for the table of contents at the end and for the film; a jump asks once more,
                # and is answered after six seconds. (The film has one key frame: each jump reads it from the start.)
                part=len(data)//2;step=max(1,len(data)//(12*6*10))
                if start==0:Server.late=0
                elif start>=len(data)-100000:Server.late=1
                elif Server.late<2:
                    Server.late=2
                    if start<part:self.wfile.write(data[start:part]);self.wfile.flush();start=part
                    while start+step<=end:self.wfile.write(data[start:start+step]);self.wfile.flush();start+=step;time.sleep(.1)
                else:time.sleep(6)
            self.wfile.write(data[start:end+1])
        except (BrokenPipeError,ConnectionResetError):pass
    def log_message(self,*args):pass
class Server(http.server.ThreadingHTTPServer):
    late=0
    # HTTPServer.server_bind looks the host's name up (socket.getfqdn) before it
    # listens. On a Mac whose DNS is slow that took 35 s for 127.0.0.1, and the
    # first test of a run met no server: it waited at 正在连接… and failed.
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name,self.server_port=self.server_address[:2]
Server((args.host,args.port),Handler).serve_forever()
