// Emby 4.9 upgrades each track selector inside a clickable label. Keep these
// controls and their playback values intact while changing the visual layout.
const assert = require('node:assert/strict');
const path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const embedded = process.argv.includes('--webengine') || Boolean(process.env.TIGEREST_ANDROID_FIXTURE);
function field(name, label) {
    return `<div class="selectContainer selectContainer-inline select${name}Container trackSelectionFieldContainer fieldItems-item hide">
      <label class="selectLabel selectLabel-inline"><div class="selectLabelText selectLabelText-inline">${label}</div>
        <div class="emby-select-wrapper emby-select-wrapper-inline">
          <select is="emby-select" data-menu="custom" label="${label}"
            class="select${name} detailTrackSelect emby-select emby-select-inline emby-select-nopointer"></select>
          <div class="selectArrowContainer selectArrowContainer-inline"><i class="selectArrow">⌄</i></div>
        </div>
      </label>
    </div>`;
}
const page = `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<style>
body{margin:0;background:#10131a;color:white;font:16px sans-serif}.itemView{position:fixed;inset:0;overflow:auto}
.hide{display:none!important}.detailMainContainer,.mainDetailButtons,.verticalFieldItems,.fieldItems{display:flex}
.verticalFieldItems{flex-direction:column;row-gap:.75em}.fieldItems{align-items:center;flex-wrap:wrap;gap:.5em 2.25ch}
.detail-lineItem{order:2}.detailNameContainer,.detail-mediaInfoPrimary{order:-1}
@media(max-width:799px){.detailTextContainer{width:100%;box-sizing:border-box;padding-inline:22px}}
.trackSelectionFieldContainer{max-width:100%;position:relative;flex-shrink:0}
.selectContainer-inline,.selectLabel-inline{display:inline-flex;align-items:center}.selectLabel-inline{flex-shrink:0}
.selectLabelText-inline{margin-inline-end:.5em}.emby-select-wrapper{position:relative;height:2.2em}
.emby-select{display:block;box-sizing:border-box;font:inherit;width:100%;height:100%;color:inherit;appearance:none;
  background:#323841;border:1px solid #888;border-radius:100em;padding-inline:1ch 3.6ch}
.emby-select-nopointer,.selectArrowContainer{pointer-events:none}.selectArrowContainer{position:absolute;right:.5em;top:.2em}
.emby-select[disabled]+.selectArrowContainer{display:none}
</style>
<div class="view itemView"><div class="itemMainScrollSlider scrollSlider">
  <div class="detailMainContainer"><div class="detailTextContainer verticalFieldItems">
    <div class="detailNameContainer detail-lineItem"><div class="itemSecondaryNameContainer"><h2 class="itemName-secondary">初遇</h2></div></div>
    <div class="detail-mediaInfoPrimary detail-lineItem">24 分钟</div>
    <form class="trackSelections fieldItems detail-lineItem hide" style="padding:0;max-width:initial">
      ${field('Source','版本')}${field('Video','视频')}${field('Audio','音频')}${field('Subtitles','字幕')}
    </form>
    <div class="detailButtons mainDetailButtons detail-lineItem">
      <button type="button" class="btnPlay raised detailButton">播放</button>
      <button type="button" class="btnResume raised detailButton hide"><span class="resumeButtonText">继续播放</span></button>
    </div>
    <div class="overview-container detail-lineItem detailText-moveup"><div class="overview-text">在漫长的旅行中，故人再次相遇。</div></div>
  </div></div>
</div></div>
${embedded ? '' : '<script src="/homeGallery.js"></script><script src="/detailPage.js"></script>'}`;

function fixture() {
    const view = document.querySelector('.itemView'), q = s => view.querySelector(s), form = q('.trackSelections');
    const controls = ['Source','Video','Audio','Subtitles'].map(name => q('.select' + name));
    const [source, video, audio, subtitles] = controls;
    const container = select => select.closest('.trackSelectionFieldContainer');
    const check = (ok, why) => { if (!ok) throw Error(innerWidth + 'px: ' + why); };
    const shown = el => !!el?.getClientRects().length;
    const changes = [], menus = [];
    function fill(select, rows, hidden = false) {
        select.replaceChildren(...rows.map(([value, label]) => new Option(label, value)));
        select.disabled = select === video || rows.length < 2;
        select.parentElement.classList.toggle('emby-select-wrapper-inline-disabled', select.disabled);
        container(select).classList.toggle('hide', hidden || !rows.length);
    }
    const disc = {Id:'disc', Name:'蓝光版', VideoType:'BluRay',
        MediaStreams:[{Type:'Video', Index:0, Width:1920, Height:1080, Codec:'hevc', DisplayTitle:'1080p HEVC'}]};
    const web = {Id:'web', Name:'网络版', MediaStreams:[{Type:'Video', Index:0, Width:1280, Height:720, Codec:'h264'}]};
    const episode = {Id:'e1', Type:'Episode', SeriesId:'show', ServerId:'srv', Name:'初遇', ImageTags:{Primary:'photo'}, MediaSources:[disc]};
    window.ApiClient = {serverId:()=>'srv', getCurrentUserId:()=>'user', getUserViews:async()=>({Items:[]}), getImageUrl:()=>'/still.svg'};
    window.TigerestDetailPage.attach({router:{back(){},show(){},showItem(){}}});
    const show = item => view.dispatchEvent(new CustomEvent('itemshow',{bubbles:true, detail:{item}}));
    controls.forEach(select => {
        select.addEventListener('change', () => changes.push(select.value));
        // data-menu=custom uses the enclosing label to open Emby's action sheet.
        select.closest('label').addEventListener('click', event => {
            event.preventDefault();
            if (!select.disabled) menus.push(select);
        });
    });
    source.addEventListener('change', () => {
        fill(video, [['0','720p H.264']]);
        fill(audio, [['5','日语 AAC']]);
        fill(subtitles, [['-1','关闭'],['6','简体中文']]);
    });
    function choose(select, value) {
        check(shown(select) && !select.disabled && select.closest('form') === form, 'original selector is usable');
        const box = container(select).getBoundingClientRect();
        for (const x of [box.left+8, box.right-6]) {
            const target = document.elementFromPoint(x, box.top + box.height/2);
            target?.click();
            check(menus.pop() === select, 'icon and arrow reach the native label');
        }
        select.focus({preventScroll:true});
        check(document.activeElement === select, 'keyboard can focus the original selector');
        select.value = value;
        select.dispatchEvent(new Event('change',{bubbles:true}));
    }
    const painted = (el, pseudo) => {
        const style = getComputedStyle(el, pseudo);
        return !['none','normal'].includes(style.content) && style.display !== 'none' && style.visibility !== 'hidden' &&
            style.opacity !== '0' && (style.content !== '""' || (parseFloat(style.width) > 0 && parseFloat(style.height) > 0));
    };
    const settled = async () => {
        const end = performance.now() + 3500;
        do {
            await new Promise(requestAnimationFrame);
            if (performance.now() > end) throw Error('detail entrance did not finish');
        } while (view.matches('.tigerest-page-pending,.tigerest-page-enter'));
        await new Promise(requestAnimationFrame);
    };
    // Emby 4.9.3 announces the sheet before dialoghelper reads its position.
    // "open" does not bubble. Check the original object immediately on return.
    function openSheet(anchor, expected, overrides = {}, kind = 'actionSheet') {
        const host = document.createElement('div'), dialog = document.createElement('div');
        host.className = 'dialogContainer';
        dialog.className = 'dialog opened dialog-transformorigin-top ' + kind;
        const options = dialog.dialogOptions = {positionTo:anchor, positionY:'bottom', positionX:'left',
            size:undefined, transformOrigin:'center top', autoRepositionY:false, ...overrides};
        host.append(dialog);
        document.body.append(host);
        try {
            dialog.dispatchEvent(new CustomEvent('open', {bubbles:false, cancelable:false}));
            check(dialog.dialogOptions === options && options.positionTo === anchor && options.positionX === 'left',
                'keep native dialog options and anchor');
            check(options.positionY === expected, anchor.className + ' ' + kind + ' expected ' + expected + ', got ' + options.positionY);
            check(dialog.classList.contains('dialog-transformorigin-bottom') === (expected === 'above') &&
                dialog.classList.contains('dialog-transformorigin-top') === (expected !== 'above'), 'animation opens from the anchor edge');
            if (expected !== 'above') check(options.transformOrigin === 'center top', 'leave other menu animations untouched');
        } finally {
            host.remove();
        }
    }
    async function verifyActionSheets() {
        await settled();
        const other = document.createElement('select'), cached = document.createElement('div');
        other.className = 'detailSelectSeason';
        other.style.cssText = 'position:fixed;top:551px;left:12px;height:36px';
        other.add(new Option('第 1 季','s1'));
        other.add(new Option('第 2 季','s2'));
        view.append(other);
        const originalStyle = form.getAttribute('style');
        function place(top) {
            // Reproduce a long title's final layout independent of the OS font.
            form.style.position = 'relative';
            form.style.top = '0px';
            form.style.top = (top - audio.getBoundingClientRect().top) + 'px';
            const r = audio.getBoundingClientRect();
            check(Math.abs(r.top - top) < 1 && Math.abs(r.height - 36) < 1 && r.bottom < innerHeight, 'visible 36px track control');
        }
        try {
            fill(source, [[disc.Id,disc.Name],[web.Id,web.Name]]);
            await settled();
            place(551);
            for (const select of [source, audio, subtitles]) {
                const r = select.getBoundingClientRect();
                const hit = document.elementFromPoint(r.left + r.width/2, r.top + r.height/2);
                hit?.click();
                check(menus.pop() === select, 'the selector under the pointer opens its own native menu');
                openSheet(select, 'above');
            }
            openSheet(other, 'bottom');
            // A cached episode can keep its select connected behind the live one.
            cached.className = 'itemView tg-detail';
            cached.dataset.tgType = 'Episode';
            cached.innerHTML = '<form class="trackSelections"></form>';
            other.className = 'detailTrackSelect';
            cached.firstChild.append(other);
            document.body.prepend(cached);
            check(shown(other) && other.getBoundingClientRect().top > 500, 'cached control has a measurable box');
            openSheet(other, 'bottom');
            openSheet(audio, 'bottom', {}, 'settingsDialog');
            openSheet(audio, 'bottom', {size:'fullscreen'});
            openSheet(audio, 'bottom', {positionClientY:0});
            openSheet(audio, 'top', {positionY:'top'});
            openSheet(subtitles, 'center', {positionY:'center'});
            audio.disabled = true;
            openSheet(audio, 'bottom');
            audio.disabled = false;
            // There is more room above, but also enough space for a menu below.
            place(370);
            openSheet(audio, 'bottom');
            show({Id:'film', ServerId:'srv', Type:'Movie'});
            place(551);
            openSheet(audio, 'bottom');
            show(episode);
            view.dispatchEvent(new CustomEvent('viewhide', {bubbles:true}));
            place(551);
            openSheet(audio, 'bottom');
            view.dispatchEvent(new CustomEvent('viewshow', {bubbles:true}));
            await settled();
            place(551);
            openSheet(audio, 'above');
        } finally {
            audio.disabled = false;
            fill(source, [[disc.Id,disc.Name]], true);
            form.setAttribute('style', originalStyle);
            other.remove();
            cached.remove();
        }
        return true;
    }
    function verifyControl(select) {
        const box = container(select);
        check(shown(select) && painted(box,'::before') && getComputedStyle(box,'::before').maskImage !== 'none',
            'icon for ' + select.className);
        check(!shown(box.querySelector('.selectArrowContainer')), 'no duplicate arrow from the native widget');
        check(painted(box,'::after') === !select.disabled, 'only selectable tracks get a menu arrow');
        check(!!select.getAttribute('aria-label') || !!select.getAttribute('aria-labelledby') ||
            shown(box.querySelector('.selectLabelText')), 'accessible name for ' + select.className);
        for (const node of [box, select.closest('label'), select.parentElement, select]) {
            const style = getComputedStyle(node);
            check(style.backgroundColor === 'rgba(0, 0, 0, 0)' && style.backgroundImage === 'none' &&
                style.boxShadow === 'none', 'no capsule on ' + node.className);
        }
    }
    async function verifyLayout() {
        await settled();
        const rect = node => node.getBoundingClientRect();
        const overview = rect(q('.overview-container')), actions = rect(q('.mainDetailButtons')), row = rect(form);
        check(overview.height && actions.height && row.height && overview.bottom <= actions.top + 1 &&
            actions.bottom <= row.top + 1, 'overview, playback, then track selectors');
        const quality = q('span.tg-track-quality');
        check(shown(quality) && painted(quality,'::before') && quality.textContent.trim() === '1080p · Blu-ray',
            'single version quality from the media stream');
        check(!shown(source) && !shown(video) && quality.tabIndex < 0 && !quality.closest('button,label,[role=button]') &&
            !quality.hasAttribute('aria-haspopup') && !painted(quality,'::after'), 'read-only quality has no menu');
        verifyControl(audio);
        verifyControl(subtitles);
        const boxes = [quality,container(audio),container(subtitles)].map(rect);
        check(boxes.every((r,i) => r.width > 0 && Math.abs(r.top + r.height/2 - boxes[0].top - boxes[0].height/2) < 3 &&
            (!i || boxes[i-1].right <= r.left + 1)), 'three non-overlapping fields in one row');
        check(view.scrollWidth <= view.clientWidth + 1 && row.left >= -1 && row.right <= innerWidth + 1,
            'the track row fits without page overflow');
        const selected = [audio,subtitles].map(s => s.selectedOptions[0]);
        const labels = selected.map(option => option.text);
        selected[0].text = '日语 · FLAC 2.0 · ' + 'Original stereo commentary '.repeat(8);
        selected[1].text = '简体中文 · ' + '简日双语特效字幕 '.repeat(12);
        await settled();
        check(view.scrollWidth <= view.clientWidth + 1 && rect(form).right <= innerWidth + 1 &&
            [audio,subtitles].every(s => rect(s).width > 0 && rect(container(s)).right <= innerWidth + 1),
            'long selected track titles cannot enlarge the page');
        // A long source and audio track can squeeze a short "Off" value to
        // zero while the subtitle icon and its arrow still look clickable.
        fill(source, [[disc.Id, '蓝光原盘 2160p HEVC HDR10 杜比视界 加长导演剪辑版'], [web.Id, web.Name]]);
        subtitles.value = '-1';
        const off = subtitles.selectedOptions[0], original = off.text;
        for (const text of ['关','关闭']) {
            off.text = text;
            await settled();
            const field = container(subtitles), label = subtitles.closest('label');
            const r = rect(field), value = rect(subtitles);
            const font = parseFloat(getComputedStyle(subtitles).fontSize);
            check(value.width >= font * text.length - 1,
                'subtitle ' + text + ' needs room between icon and arrow, got ' + value.width);
            check(rect(form).right <= innerWidth + 1 && form.scrollWidth <= form.clientWidth + 1 &&
                [source,audio].every(s => rect(s).width >= font && rect(container(s)).right <= r.left + 1),
                'long neighbouring fields stay visible');
            for (const x of [r.left + 6, r.right - 5]) {
                check(label.contains(document.elementFromPoint(x, r.top + r.height/2)), 'subtitle icon and arrow hit the label');
            }
        }
        off.text = original;
        subtitles.value = '4';
        fill(source, [[disc.Id,disc.Name]], true);
        selected.forEach((option, i) => { option.text = labels[i]; });
        await settled();
        return true;
    }
    async function verifyTransitions() {
        choose(audio,'2'); choose(subtitles,'8');
        const resume = q('.btnResume');
        check(!q('.tg-track-time'), 'no timestamp without a playback position');
        resume.classList.remove('hide');
        show({...episode,UserData:{PlaybackPositionTicks:642e7}});
        check(resume.lastElementChild?.textContent === '10:42' && resume.querySelector('.resumeButtonText'),
            'real position follows the native resume label');
        show({...episode,UserData:{PlaybackPositionTicks:3733e7}});
        check(resume.querySelectorAll('.tg-track-time').length === 1 && resume.lastElementChild.textContent === '01:02:13',
            'refresh updates the same position with hours');
        resume.classList.add('hide');
        fill(video,[['0','1080p HEVC']]);
        await settled();
        check(shown(video) && video.disabled && video.selectedOptions[0]?.text === '1080p HEVC' &&
            !shown(q('span.tg-track-quality')), 'native read-only video replaces the fallback without duplication');
        verifyControl(video);
        fill(source,[[disc.Id,disc.Name],[web.Id,web.Name]]);
        show({...episode, Id:'e2', MediaSources:[disc,web]});
        await settled();
        verifyControl(source);
        check(!shown(video) && !shown(q('span.tg-track-quality')) && source.options.length === 2,
            'the version picker replaces both read-only descriptions');
        choose(source,'web');
        await settled();
        check(audio.disabled && audio.value === '5' && subtitles.value === '-1', 'source change updates native defaults');
        verifyControl(audio);
        choose(subtitles,'6');
        check(changes.join('|') === '2|8|web|6' && source.value === 'web' && subtitles.value === '6',
            'existing listeners and playback values survive switching');
        container(subtitles).classList.add('hide');
        form.classList.add('hide');
        await settled();
        check(!shown(form) && controls.every(s => !shown(s)), 'hidden native form stays hidden');
        form.classList.remove('hide');
        fill(source,[[disc.Id,disc.Name]],true); fill(video,[]);
        show(episode);
        await settled();
        check(!shown(subtitles) && shown(q('span.tg-track-quality')), 'late hidden field stays hidden on reuse');
        show({Id:'show', Type:'Series', ServerId:'srv'});
        await settled();
        check(!q('.tg-track-quality, .tg-track-time') && controls.every(s => form.contains(s)), 'new item restores native fields');
        window.TigerestDetailPage.dispose();
        return true;
    }
    window.trackFixture = {verifyLayout,verifyTransitions,verifyActionSheets};
    view.dispatchEvent(new CustomEvent('viewshow',{bubbles:true}));
    fill(source,[[disc.Id,disc.Name]],true);
    fill(video,[]);
    // Use the prototype's actual labels. A short "Off" would mask wrapping at 390px.
    fill(audio,[['1','日语 · FLAC 2.0'],['2','国语 · AAC 2.0']]);
    fill(subtitles,[['-1','关闭'],['4','简体中文'],['8','繁体中文']]);
    subtitles.value = '4';
    form.classList.remove('hide');
    show(episode);
}

withBrowser({
    '/':{type:'text/html',body:page},
    '/homeGallery.js':{path:path.join(__dirname,'../native/homeGallery.js')},
    '/detailPage.js':{path:path.join(__dirname,'../native/detailPage.js')},
    '/still.svg':{type:'image/svg+xml',body:'<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360"><rect width="640" height="360" fill="#405878"/></svg>'}
},async ({call,evaluate}) => {
    await evaluate('(' + fixture.toString() + ')()');
    await call('Emulation.setDeviceMetricsOverride',{width:1280,height:684,deviceScaleFactor:1,mobile:false});
    assert.equal(await evaluate('trackFixture.verifyActionSheets()'), true);
    for (const width of [1440,900,402,390,360,320]) {
        await call('Emulation.setDeviceMetricsOverride',{width,height:900,deviceScaleFactor:1,mobile:false});
        assert.equal(await evaluate('trackFixture.verifyLayout()'), true);
    }
    assert.equal(await evaluate('trackFixture.verifyTransitions()'), true);
    console.log(JSON.stringify({passed:true}));
}).catch(error => { console.error(error); process.exitCode = 1; });
