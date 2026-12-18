// The fixture's apploader.js: the one script of the stock page besides the
// import map, so the skin filter keeps it. It says on the page what ran and
// what is left of the tags a server skin added (Tests/fixtures/skin.html).
(function () {
    const prefix = location.pathname.split('/')[1];
    const key = 'skin-fixture-visits:' + prefix;
    const visit = Number(localStorage.getItem(key) || 0) + 1;
    localStorage.setItem(key, String(visit));
    // As the web client's own loader does, the app's stylesheet and scripts (a classic one
    // and a module), and later a page's script (a detail page opened after the home).
    function add(tag, attributes) {
        const node = document.createElement(tag);
        for (const [name, value] of Object.entries(attributes)) node.setAttribute(name, value);
        document.head.appendChild(node);
    }
    add('link', {rel: 'stylesheet', href: 'css/site.css'});
    add('script', {src: 'modules/app.js'});
    add('script', {type: 'module', src: 'modules/appmodule.js'});
    setTimeout(() => add('script', {src: 'modules/itemdetails.js'}), 400);
    const ran = (name, count) => name + ' ' + (count === 1 ? '运行' : count ? '运行' + count + '次' : '未运行');
    function report() {
        const server = window.TigerestServer;
        const probe = document.getElementById('skin-probe');
        document.getElementById('skin-status').textContent = ['皮肤夹具 ' + prefix + ' 第' + visit + '次',
            '皮肤脚本 ' + (window.tigerestSkinMod ? '运行' + window.tigerestSkinMod + '次' : '未运行'),
            '样式表 ' + (document.querySelector('link[rel~="stylesheet"][href*="mod.css"]') ? '在' : '已删'),
            '样式 ' + (probe && getComputedStyle(probe).color === 'rgb(255, 0, 0)' ? '生效' : '未生效'),
            '导入表 ' + (document.querySelector('script[type="importmap"]') ? '在' : '缺'),
            ran('应用脚本', window.tigerestAppScript), ran('应用模块', window.tigerestAppModule), ran('详情脚本', window.tigerestAppDetail),
            '应用样式 ' + (getComputedStyle(document.getElementById('app-probe')).color === 'rgb(0, 160, 0)' ? '生效' : '未生效'),
            '载入器 运行',
            '服务器 ' + (server ? (server.kind || '未知') + ' ' + (server.version || '—') : '无')].join(' · ');
    }
    window.addEventListener('load', report);
    document.addEventListener('DOMContentLoaded', report);
    if (window.TigerestServer) window.TigerestServer.ready.then(() => setTimeout(report, 50));
    setInterval(report, 500);
})();
