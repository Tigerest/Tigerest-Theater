// community_browser.cjs with the native pages switched on. work() also gets
//   native.<name>(...)     every function of window.api.nativePagesTest (src/ui/NativePagesTest.h), as a promise
//   native.until(check, what)     polls native.state() until check(state) is true, and gives that state
// options.stage: a QML file that stands in for the client's own stage.
// options.shots: the folder for native.grab().
// options.geometry: 'x,y,width,height' of the window. By default on the main screen;
// TIGEREST_NATIVE_GEOMETRY names another place for a whole run.
const fs=require('node:fs');
const path=require('node:path');
const {setTimeout:delay}=require('node:timers/promises');
const withBrowser=require('./community_browser.cjs');
const VERSION=JSON.parse(fs.readFileSync(path.resolve(__dirname,'../resources/settings/settings_description.json'),'utf8')).find(section=>section.section==='__meta__').version;
const NAMES=['state','find','evaluate','move','press','release','click','clickItem','wheel','pinch','key','type','host','grab','colours'];

module.exports=(routes,work,{stage='',shots='',geometry=process.env.TIGEREST_NATIVE_GEOMETRY||'300,150,1280,800',settings={},prepareProfile,...options}={})=>{
    const before={...process.env};
    if(stage)process.env.TIGEREST_NATIVE_STAGE=path.resolve(stage);
    if(shots)process.env.TIGEREST_NATIVE_SHOTS=path.resolve(shots);
    return withBrowser(routes,async context=>{
        const native=Object.fromEntries(NAMES.map(name=>[name,(...args)=>context.evaluate(
            `window.apiPromise.then(api=>new Promise(done=>api.nativePagesTest.${name}(...${JSON.stringify(args)},done)))`)]));
        native.until=async(check,what,limit=5000)=>{
            let state;
            for(const end=Date.now()+limit;Date.now()<end;await delay(40)){state=await native.state();if(check(state))return state;}
            const log=withBrowser.clientLog(context.profile).split('\n').filter(line=>/Native pages|LoadRequest|process ended|\.qml/.test(line)).slice(-20).join('\n');
            throw Error('waited for '+what+': '+JSON.stringify(state)+'\n'+log);
        };
        await work({...context,native});
    },{gpu:true,...options,args:['--log-level','debug',...(options.args??[])],prepareProfile:async(profile,folder,...rest)=>{
        fs.writeFileSync(path.join(folder,'storage.json'),JSON.stringify({version:VERSION,sections:{state:{geometry}}}));
        await prepareProfile?.(profile,folder,...rest);
    },settings:{...settings,main:{nativePages:true,...settings.main}}}).finally(()=>{
        for(const name of ['TIGEREST_NATIVE_STAGE','TIGEREST_NATIVE_SHOTS'])if(name in before)process.env[name]=before[name];else delete process.env[name];
    });
};
Object.assign(module.exports,{SKIP_CODE:withBrowser.SKIP_CODE,clientLog:withBrowser.clientLog});
