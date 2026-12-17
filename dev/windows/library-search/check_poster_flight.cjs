// Poster flight from Emby's own library page to the item's detail page, in a
// narrow portrait window (the layout below 900 px wide). Signs in to the
// throwaway local Emby (emby_setup.py), opens the series library, presses a
// series card with real mouse events and reports where the flying poster
// landed against the detail page's visible poster.
//
// usage: node check_poster_flight.cjs <client exe> --webengine <session.json> [--size=640x1240] [--shots=<dir>]
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {execFileSync} = require('node:child_process');
const withClient = require('./emby_client.cjs');

const option = (name, fallback) => (process.argv.find(a => a.startsWith(`--${name}=`)) || '').split('=')[1] || fallback;
const [width, height] = option('size', '640x1240').split('x').map(Number);
const shots = option('shots', '');

// Resizes the client's top-level window (Win32), so Emby lays the page out as it would for the user.
function resize(pid) {
    const script = `Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class R { public delegate bool P(IntPtr h, IntPtr l);
[DllImport("user32.dll")] static extern bool EnumWindows(P p, IntPtr l);
[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
[DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int hh, uint f);
public static int Go(uint target, int w, int h) { int n = 0; EnumWindows((hw, l) => { uint p; GetWindowThreadProcessId(hw, out p);
 if (p == target && IsWindowVisible(hw)) { ShowWindow(hw, 9); SetWindowPos(hw, IntPtr.Zero, 60, 20, w, h, 0x0004); n++; } return true; }, IntPtr.Zero); return n; } }
'@
[R]::Go(${pid}, ${width}, ${height})`;
    return execFileSync('powershell', ['-NoProfile', '-Command', script], {encoding: 'utf8'}).trim();
}

withClient(async ({call, evaluate, until, delay, process: child, session}) => {
    const shot = async name => {
        if (!shots) return;
        const {data} = await call('Page.captureScreenshot', {format: 'png'});
        fs.mkdirSync(shots, {recursive: true});
        fs.writeFileSync(path.join(shots, name + '.png'), Buffer.from(data, 'base64'));
    };
    const click = async (x, y) => {
        for (const type of ['mouseMoved', 'mousePressed', 'mouseReleased'])
            await call('Input.dispatchMouseEvent', {type, x, y, button: type === 'mouseMoved' ? 'none' : 'left', clickCount: type === 'mouseMoved' ? 0 : 1});
    };
    console.log('resized windows:', resize(child.pid));
    await delay(800);
    const viewport = await evaluate('({w:innerWidth,h:innerHeight,dpr:devicePixelRatio,version:ApiClient?.serverVersion?.()||null})');
    console.log('viewport', JSON.stringify(viewport));

    // The series library, opened the way a user does: Emby's own link to it.
    const api = 'window.TigerestLibrarySearch.instance.connectionManager.currentApiClient()';
    const views = await evaluate(`${api}.getUserViews({}, ${api}.getCurrentUserId()).then(r=>r.Items.map(i=>({id:i.Id,name:i.Name,type:i.CollectionType})))`);
    const tv = views.find(v => v.type === 'tvshows');
    assert.ok(tv, 'series library: ' + JSON.stringify(views));
    await delay(4000);
    await shot('1-home');
    // Emby's own link, or the client's home library tile with the library's name.
    const link = await until(`(()=>{const a=[...document.querySelectorAll('a[href*="${tv.id}"],button[data-id="${tv.id}"],[data-id="${tv.id}"]')]
        .concat([...document.querySelectorAll('body *')].filter(n=>n.childElementCount===0&&n.textContent.trim()===${JSON.stringify(tv.name)}))
        .map(n=>n.getBoundingClientRect()).find(r=>r.width>4&&r.height>4&&r.top>=0&&r.bottom<=innerHeight);return a&&{x:a.x+a.width/2,y:a.y+a.height/2};})()`, 'library link on the home page', 100)
        .catch(async error => {
            console.log('links:', JSON.stringify(await evaluate(`[...document.querySelectorAll('a[href],[data-id]')].filter(n=>n.getBoundingClientRect().width>4)
                .slice(0,40).map(n=>(n.getAttribute('href')||'')+' #'+(n.dataset.id||'')+' '+(n.textContent||'').trim().slice(0,20))`)));
            throw error;
        });
    await click(link.x, link.y);
    // The home tile selects the library on the home page; its 查看更多 opens Emby's library page.
    if (!await until(`location.href.includes(${JSON.stringify(tv.id)})`, 'library page', 30).catch(() => false)) {
        const more = await until(`(()=>{const n=[...document.querySelectorAll('body *')].find(n=>n.childElementCount<=1&&/^查看更多/.test(n.textContent.trim())&&n.getBoundingClientRect().width>4);
            if(!n)return null;n.scrollIntoView({block:'center'});const r=n.getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2};})()`, '查看更多', 100);
        await delay(400);
        await click(more.x, more.y);
    }
    const card = await until(`(()=>{const page=[...document.querySelectorAll('.page:not(.hide)')].at(-1);if(!page||!/parentId=${tv.id}|${tv.id}/.test(location.href))return null;
        const img=[...page.querySelectorAll('.card .cardImageContainer,.card img.cardImage')].map(n=>n.getBoundingClientRect()).find(r=>r.width>20&&r.top>40&&r.bottom<innerHeight-60);
        return img&&{x:img.x+img.width/2,y:img.y+img.height/2,w:img.width,h:img.height,url:location.href};})()`, 'series card in the library', 600);
    console.log('library card', JSON.stringify(card));
    await delay(1500);
    await shot('2-library');

    // Presses a card, follows the flying poster and the new page's main image and
    // backdrop frame by frame, and reports where the poster landed.
    const fly = async (point, name) => {
        await evaluate(`window.__flight=[];window.__t0=performance.now();window.__before=location.href;window.__lastRun=window.TigerestHomeTransitions?.last;(function sample(){const p=document.querySelector('.tigerest-motion-poster');const r=p&&p.getBoundingClientRect();
            const page=[...document.querySelectorAll('.page:not(.hide)')].at(-1),detail=page&&location.href!==window.__before?page:null;
            const main=detail?.querySelector('.detailImageContainer-main'),back=detail?.querySelector('.itemBackdropContainer > .itemBackdrop');
            const size=n=>{if(!n)return null;const b=n.getBoundingClientRect();return Math.round(b.width)+'x'+Math.round(b.height);};
            window.__flight.push({t:Math.round(performance.now()-window.__t0),poster:r&&{x:r.x,y:r.y,w:r.width,h:r.height},
                main:main&&{size:size(main),cards:main.querySelectorAll('.card').length,cls:main.className.replace(/detailImageContainer|flex|justify-content-center|flex-direction-column|itemsContainer/g,'').trim().slice(0,60),display:getComputedStyle(main).display},
                back:size(back)});if(window.__flight.length<400)requestAnimationFrame(sample);})();true`);
        await click(point.x, point.y);
        await until(`location.href!==window.__before&&!window.TigerestHomeTransitions?.busy&&window.TigerestHomeTransitions?.last&&window.TigerestHomeTransitions.last!==window.__lastRun`, name + ' page after the flight', 600);
        // Emby zooms a hovered card; the pointer is left where the card was pressed.
        await call('Input.dispatchMouseEvent', {type: 'mouseMoved', x: 2, y: 2, button: 'none'});
        await delay(400);
        await shot(name);
        return evaluate(`(()=>{const last=window.TigerestHomeTransitions.last;
            const page=[...document.querySelectorAll('.page:not(.hide)')].at(-1);
            const box=n=>{const r=n.getBoundingClientRect();return {x:Math.round(r.x),y:Math.round(r.y),w:Math.round(r.width),h:Math.round(r.height)};};
            const visible=n=>{const r=n.getBoundingClientRect();return r.width>1&&r.height>1&&getComputedStyle(n).visibility!=='hidden';};
            const flight=window.__flight.filter(f=>f.poster);
            const timeline=[];for(const f of window.__flight){const key=JSON.stringify([f.main,f.back]);if(timeline.at(-1)?.key!==key)timeline.push({key,t:f.t,main:f.main,back:f.back});}
            // Wider than 50em the item page shows its art top right (native/detailPage.js) and hides the poster.
            const main=[...page.querySelectorAll('.tg-detail-art img')].find(visible)||[...page.querySelectorAll('.detailImageContainer-main img.cardImage')].find(visible)||[...page.querySelectorAll('.detailImageContainer-main .cardImageContainer')].find(visible);
            const back=[...page.querySelectorAll('.itemBackdropContainer > .itemBackdrop')].find(visible);
            const landed=flight.at(-1)?.poster;
            return {metric:{kind:last.kind,aim:last.aim,fallback:last.fallback,aimErrorPx:last.aimErrorPx,landingErrorPx:last.landingErrorPx,targetMs:Math.round(last.targetMs),totalMs:Math.round(last.totalMs)},
                landed:landed&&{x:Math.round(landed.x),y:Math.round(landed.y),w:Math.round(landed.w),h:Math.round(landed.h)},main:main&&box(main),backdrop:back&&box(back),
                url:location.href.replace(/^.*#!/,''),timeline:timeline.map(({key,...rest})=>rest)};})()`);
    };
    const near = (a, b) => !!a && !!b && Math.max(...['x', 'y', 'w', 'h'].map(k => Math.abs(a[k] - b[k]))) < 3;

    const series = await fly(card, '3-series');
    console.log('series', JSON.stringify(series));
    // An episode's 16:9 image is hidden below 50em; Emby shows it as the top backdrop.
    // Emby 4.9 draws the season's episodes as virtual-scroll cards without data-id.
    const episode = await until(`(()=>{const page=[...document.querySelectorAll('.page:not(.hide)')].at(-1);
        const n=[...page.querySelectorAll('.backdropCard .cardImageContainer')].find(n=>n.getBoundingClientRect().width>20);
        if(!n)return null;n.scrollIntoView({block:'center'});const r=n.getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2};})()`, 'episode card on the series page', 100)
        .catch(async error => {
            console.log('cards:', JSON.stringify(await evaluate(`[...[...document.querySelectorAll('.page:not(.hide)')].at(-1).querySelectorAll('.card')].slice(0,6).map(c=>c.outerHTML.slice(0,260))`)));
            throw error;
        });
    await delay(800);
    const episodeResult = await fly(episode, '4-episode');
    console.log('episode', JSON.stringify(episodeResult));
    // Wider than 50em the episode page shows its own 16:9 image; narrower, only the backdrop.
    const verdict = {seriesOnPoster: near(series.landed, series.main), episodeOnItsImage: near(episodeResult.landed, episodeResult.main || episodeResult.backdrop)};
    console.log('verdict', JSON.stringify(verdict));
    assert.ok(verdict.seriesOnPoster, 'the series poster lands on the detail page poster (its art wider than 50em)');
    assert.ok(verdict.episodeOnItsImage, 'the episode thumbnail lands on its image (the backdrop below 50em)');
}, {visible: true, gpu: true}).catch(error => { console.error(error); process.exitCode = 1; });
