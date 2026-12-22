// The real gallery header, detail controller and community plug-in on the
// Emby 4.9 section boundaries, with optional 4.10 flex spacing.
const assert = require('node:assert/strict');
const path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const embedded = process.argv.includes('--webengine') || !!process.env.TIGEREST_ANDROID_FIXTURE;
const scripts = ['communityClient', 'communityMessages', 'communityPlugin', 'homeGallery', 'detailPage'];
const routes = Object.fromEntries(scripts.map(name => ['/' + name + '.js', {path: path.join(__dirname, '../native', name + '.js')}]));
routes['/'] = {type: 'text/html', body: `<!doctype html><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
body{margin:0;color:white;background:#10131a;font:16px system-ui}.hide,[hidden]{display:none!important}
.verticalSections{display:flex;flex-direction:column}.itemView{height:100vh;overflow:auto}
.verticalSection{min-height:60px}.topDetailsContainer{display:flex;flex-direction:column}
.topDetailsMain{padding-bottom:7.2px;margin-bottom:-7.2px}
.mainDetailButtons{display:flex;margin-bottom:3.6px}
.spaced .verticalSections{row-gap:28.848px}
</style>
<div class="skinHeader"><div class="headerRight"></div></div>
<div class="itemView view" style="--tgs-accent:#45aade"><div class="itemMainScrollSlider verticalSections">
  <div class="topDetailsContainer"><div class="topDetailsMain"><div class="detailMainContainer">
    <div class="detailTextContainer"><h1 class="itemName-primary">星海</h1>
      <div class="mainDetailButtons"><button class="detailButton btnPlay">播放</button></div>
    </div>
  </div></div><div class="trackListSection hide">原生季列表</div></div>
</div></div>
<template id="more">
  <div class="details-additionalContent verticalSections">
    <div class="seriesItemsSection verticalSection"><button>原生剧集</button></div>
    <div class="moreFromSeasonSection verticalSection hide">本季其他集</div>
    <div class="peopleSection verticalSection hide">演员</div>
    <div class="similarSection verticalSection">同类作品</div>
    <div class="aboutSection verticalSection"><div class="verticalSections">
      ${['genres','tags','studios','links'].map(name => `<div class="verticalSection ${name}Section"><a href="#${name}">${name}</a></div>`).join('')}
    </div></div>
  </div>
</template>
${embedded ? '' : scripts.map(name => `<script src="/${name}.js"></script>`).join('')}`};

withBrowser(routes, async ({call, evaluate}) => {
    const result = await evaluate('(' + (async function () {
        const check = (ok, text) => { if (!ok) throw Error(text); };
        async function waitFor(test, text) {
            for (let i = 0; i < 150; ++i) {
                if (test()) return;
                await new Promise(resolve => setTimeout(resolve, 20));
            }
            throw Error('Timed out: ' + text);
        }
        await waitFor(() => window.TigerestDetailPage && window.TigerestHomeGallery && window._communityPlugin, 'client scripts');
        const view = document.querySelector('.itemView'), find = sel => view.querySelector(sel);
        const tab = key => find('[data-tg-tab="' + key + '"]');
        const visible = node => !!node?.getClientRects().length;
        const active = () => find('.tg-detail-section-head [aria-selected=true]')?.dataset.tgTab;
        const emit = (name, item) => view.dispatchEvent(new CustomEvent(name, {bubbles: true, detail: {item}}));
        const series = {Type:'Series', Id:'show', Name:'星海'};
        const season = {Type:'Season', Id:'s1', SeriesId:'show', Name:'第 1 季', IndexNumber:1};
        const episode = {Type:'Episode', Id:'e1', SeriesId:'show', SeasonId:'s1', Name:'起航', IndexNumber:1};
        const api = window.ApiClient = {serverId: () => 'srv', getCurrentUserId: () => 'user',
            accessToken: () => 'fixture', serverAddress: () => location.origin};
        const router = {back() {}, showItem() {}, show() {}};
        window.TigerestDetailPage.attach({router});
        emit('viewshow');
        emit('itemshow', series);
        check(!find('.tg-detail-sections'), 'wait for the native section host');
        const addSections = () => document.querySelector('#more').content.firstElementChild.cloneNode(true);
        const extra = addSections(), original = [...extra.children];
        find('.itemMainScrollSlider').append(extra);
        await waitFor(() => active() === 'episodes', 'lazy section host');
        check(extra.firstElementChild.matches('.tg-detail-sections[data-tigerest-owned="detail-page"]'), 'tabs at start of extra content');
        check([...find('.tg-detail-section-head[role=tablist]').children].map(button => button.textContent).join('|') ===
            '剧集|评论|演职人员|作品资料|相关推荐', 'labels without a made-up count');
        const line = getComputedStyle(tab('episodes'), '::after');
        check(getComputedStyle(tab('episodes')).color === 'rgb(255, 255, 255)' &&
            line.backgroundColor === 'rgb(69, 170, 222)' && parseFloat(line.height) > 0 &&
            parseFloat(line.width) <= 2.1 * parseFloat(getComputedStyle(tab('episodes')).fontSize),
            'white selected label with a short underline using the custom accent');
        const native = find('.seriesItemsSection'), about = find('.aboutSection'), cast = find('.peopleSection'), related = find('.similarSection');
        const facts = () => about.querySelectorAll('a').length === 4 && [...about.querySelectorAll('a')].every(visible);
        check(visible(native) && !visible(about) && !visible(related), 'no episodes API keeps the native strip');
        const hero = find('.detailMainContainer').getBoundingClientRect().top;
        tab('cast').click();
        check(!visible(native) && visible(find('.tg-detail-section-empty')), 'empty cast');
        cast.classList.remove('hide');
        await waitFor(() => visible(cast) && !visible(find('.tg-detail-section-empty')), 'lazy cast arrives');
        tab('facts').click();
        check(!visible(cast) && facts(), 'genres, tags, studios and links remain native');
        tab('related').click();
        check(!visible(about) && visible(related), 'related section');
        check(find('.detailMainContainer').getBoundingClientRect().top === hero, 'changing tabs leaves the hero still');
        const currentTabs = find('.tg-detail-sections');
        emit('viewhide');
        emit('viewshow');
        check(find('.tg-detail-sections') === currentTabs && active() === 'related' && visible(related),
            'returning to a cached page keeps its selected tab and original list');

        native.classList.add('hide');
        about.classList.add('hide'); // Emby 4.9 hides this parent on seasons, even with populated links.
        const tracks = find('.trackListSection');
        tracks.classList.remove('hide');
        emit('itemshow', season);
        check(!currentTabs.isConnected && active() === 'episodes' && visible(tracks), 'season gets a fresh tab list and native episodes');
        tab('facts').click();
        check(!visible(tracks) && facts(), 'populated season metadata can be reached');
        tab('episodes').click();
        check(visible(tracks) && !visible(about), 'back to the season list');
        emit('viewhide');
        emit('viewshow');
        check(!visible(about) && visible(tracks), 'native tracks remain available on return');

        // Direct season links can have none of the parent show's metadata.
        const info = about.firstElementChild;
        info.remove();
        cast.innerHTML = '<h2 class="sectionTitle">演员</h2><div class="emby-scroller"><div class="itemsContainer"></div></div>';
        related.classList.add('hide');
        emit('itemshow', {...season, Id:'s2', IndexNumber:2, Name:'第 2 季'});
        const seasonTabs = ['cast', 'facts', 'related'];
        await waitFor(() => seasonTabs.every(key => !visible(tab(key))), 'empty season tabs hidden');
        check(active() === 'episodes' && visible(tracks), 'bare season keeps its episode list');
        related.classList.remove('hide');
        await waitFor(() => visible(tab('related')), 'late season recommendations');
        const previous = visible(tab('comments')) ? tab('comments') : tab('episodes');
        const arrow = key => document.activeElement.dispatchEvent(new KeyboardEvent('keydown', {key, bubbles:true, cancelable:true}));
        previous.click();
        arrow('ArrowRight');
        check(document.activeElement === tab('related') && visible(related), 'right skips hidden season tabs');
        arrow('ArrowLeft');
        check(document.activeElement === previous, 'left skips hidden season tabs');
        tab('related').click();
        related.classList.add('hide');
        await waitFor(() => active() === 'episodes' && !visible(tab('related')) && visible(tracks), 'removed selection returns to episodes');
        check(document.activeElement === tab('episodes'), 'restore keyboard focus when the selected tab disappears');
        cast.querySelector('.itemsContainer').innerHTML = '<div class="card">演员</div>';
        await waitFor(() => visible(tab('cast')), 'delayed nested cast card restores its tab');
        tab('cast').click();
        check(visible(cast.querySelector('.card')), 'late cast card is visible');
        about.append(info);
        related.classList.remove('hide');
        await waitFor(() => seasonTabs.every(key => visible(tab(key))), 'restored season tabs');
        tab('facts').click();
        check(facts(), 'restored season metadata');

        // Only the data source is simulated. Exercise the real panel placement,
        // page total and reply anchor, with no access to a media server.
        window.TigerestCommunityAccount = undefined;
        window.TigerestCommunityClient.trustedServerId = 'srv';
        window.fetch = async () => { throw Error('unexpected request'); };
        window.TigerestCommunityClient.prototype.messageSummary = async () => ({unreadCount: 2});
        const author = {id: 'a', name: '作者'};
        const comment = {id:'c1', topicId:'topic', author, state:'visible', body:'留言', createdAt:'2026-12-01T00:00:00Z'};
        const mountCommunity = () => {
            const plugin = new window._communityPlugin({connectionManager: {currentApiClient: () => api}, appRouter: router});
            plugin.client.me = async () => ({author});
            plugin.client.resolve = async () => ({id:'topic', title:'星海'});
            plugin.client.comments = async () => ({items:[comment], rootCount:128, nextCursor:null});
            return plugin;
        };
        const plugin = mountCommunity();
        tracks.classList.add('hide');
        const more = find('.moreFromSeasonSection');
        more.classList.remove('hide');
        api.getSeasons = async () => ({Items:[season]});
        let finish;
        api.getEpisodes = () => new Promise(resolve => { finish = resolve; });
        emit('itemshow', episode);
        await waitFor(() => finish && tab('comments')?.querySelector('small')?.textContent === '128', 'real pagination total');
        check(visible(more) && !visible(find('#tigerest-community')), 'native episodes stay until the async load succeeds');
        const size = node => parseFloat(getComputedStyle(node).fontSize);
        check(size(tab('comments').querySelector('small')) < size(tab('comments')), 'count is smaller than its label');
        tab('comments').click();
        const draft = find('#tigerest-community textarea');
        draft.value = '评论草稿';
        finish({Items:[episode], TotalRecordCount:1});
        await waitFor(() => find('.tg-detail-episodes[data-tg-episodes-ready=true] .tg-ep-card'), 'real episode panel ready');
        check(active() === 'comments' && visible(find('#tigerest-community')) && !visible(find('.tg-ep-card')), 'late episodes never steal the current tab');
        tab('episodes').click();
        check(visible(find('.tg-ep-card')) && !visible(more), 'only the new episode strip shows after success');
        await plugin.openDiscussion({availability:'available',location:{embyServerId:'srv', itemId:'e1', topicId:'topic',
            scope:'episode', rootId:'c1', commentId:'c1', canNavigate:true}});
        await waitFor(() => active() === 'comments' && document.activeElement === find('.tc-highlight'), 'message opens and focuses its hidden comment');
        check(draft.value === '评论草稿' && draft.isConnected, 'switching tabs preserves the form');
        tab('episodes').click();
        find('.tc-pagination').hidden = true;
        await waitFor(() => tab('comments').textContent === '评论', 'discard stale count');
        check(active() === 'episodes', 'an old highlight does not trap tab selection');
        plugin.destroy();
        emit('itemshow', {Id:'movie', Type:'Movie'});
        check(!find('.tg-detail-sections') && !find('[data-tg-section-inactive]') && visible(more) &&
            original.every((node, i) => extra.children[i] === node), 'switching to a movie restores native nodes in original order');
        delete api.getEpisodes;
        emit('itemshow', series);
        extra.replaceWith(addSections());
        await waitFor(() => visible(find('.seriesItemsSection')) && active() === 'episodes', 'replacement native sections');
        check(view.querySelectorAll('.tg-detail-sections').length === 1, 'one tab list on view reuse');
        tab('related').click();
        emit('viewhide');
        api.getCurrentUserId = () => 'second-user';
        emit('viewshow');
        check(!find('.tg-detail-sections') && !find('[data-tg-section-inactive]'), 'account change clears cached content');
        emit('itemshow', series);
        check(active() === 'episodes', 'new account starts with a fresh tab list');
        // 4.10 adds a flex gap both before the tab list and between the tab
        // list and its sibling panels. A standalone movie still needs its title.
        window.measureSections = async (spaced, single) => {
            view.classList.toggle('spaced', spaced);
            const community = mountCommunity();
            try {
                emit('itemshow', {Id:'movie', Type:'Movie'});
                check(visible(find('#tigerest-community h2')), 'standalone comment heading');
                emit('itemshow', single ? episode : series);
                await waitFor(() => tab('comments')?.querySelector('small')?.textContent === '128', 'comment panel');
                tab('comments').click();
                const rect = selector => find(selector).getBoundingClientRect();
                const head = rect('.tg-detail-section-head');
                const top = rect('.topDetailsContainer');
                const toolbar = rect('#tigerest-community .tc-content > .tc-toolbar');
                check(toolbar.height > 0 && head.height > 0, 'visible toolbar and tabs');
                const layout = {
                    // In the client the page has its own frame around the buttons.
                    live:Boolean(document.querySelector('.tg-detail-live')),
                    width:innerWidth, spaced, single, height:head.height,
                    gap:rect('.details-additionalContent').top - top.bottom,
                    controls:head.top - rect('.mainDetailButtons').bottom,
                    title:visible(find('#tigerest-community h2')), tools:toolbar.top - head.bottom
                };
                tab('facts').click();
                layout.facts = rect('.aboutSection').top - rect('.tg-detail-section-head').bottom;
                tab('episodes').click();
                return layout;
            } finally { community.destroy(); }
        };
        return true;
    }).toString() + ')()');
    assert.equal(result, true);
    for (const width of embedded ? [null] : [320, 390, 402, 768, 1200, 1600]) {
        if (width) await call('Emulation.setDeviceMetricsOverride', {width, height:900, deviceScaleFactor:1, mobile:false});
        const ok = await evaluate(`(() => {
            const head = document.querySelector('.tg-detail-section-head');
            const tabs = [...head.querySelectorAll('[role=tab]')];
            tabs[0].click();
            const key = k => document.activeElement.dispatchEvent(new KeyboardEvent('keydown', {key:k, bubbles:true, cancelable:true}));
            const shown = i => {
                const box = head.getBoundingClientRect(), r = tabs[i].getBoundingClientRect();
                return document.activeElement === tabs[i] && tabs[i].getAttribute('aria-selected') === 'true' &&
                    r.left >= box.left - 1 && r.right <= box.right + 1 && r.height >= 44 && r.width > 0;
            };
            key('End'); if (!shown(4)) return false;
            key('ArrowRight'); if (!shown(0)) return false;
            key('ArrowLeft'); if (!shown(4)) return false;
            key('Home'); return shown(0) && head.getBoundingClientRect().right <= innerWidth + 1;
        })()`);
        assert.ok(ok, 'roving focus and full tab visibility at ' + (width || 'embedded viewport'));
        for (const spaced of [true,false]) for (const single of [false,true]) {
            const m = await evaluate(`window.measureSections(${spaced},${single})`);
            const label = JSON.stringify(m), nativeGap = spaced ? 28.848 : 0;
            if (m.width <= 760) {
                assert.ok(m.gap >= 10 && m.gap <= 14 && m.controls >= 0 && m.controls <= (m.live ? 46 : 18), 'phone hero gap ' + label);
                assert.ok(Math.abs(m.height - 44) < 1, 'phone tab height ' + label);
            } else {
                assert.ok(Math.abs(m.gap - nativeGap) < 1, 'preserve wide hero gap ' + label);
            }
            assert.ok(!m.title && m.tools >= 0 && m.tools <= 16, 'comments start at the toolbar ' + label);
            assert.ok(Math.abs(m.facts - nativeGap) < 1, 'native metadata gaps preserved ' + label);
        }
    }
    const cleared = await evaluate(`(async () => {
        const view = document.querySelector('.itemView');
        view.remove();
        await Promise.resolve();
        return !view.querySelector('.tg-detail-sections, [data-tg-section-inactive]');
    })()`);
    assert.ok(cleared, 'Emby view eviction releases the tab list and native visibility');
    await evaluate('window.TigerestDetailPage.dispose()');
    console.log(JSON.stringify({passed:true}));
}).catch(error => { console.error(error); process.exitCode = 1; });
