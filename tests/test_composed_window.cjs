// The trial of issue 55 (ComposedWindow in src/main.cpp): with TIGEREST_COMPOSED_WINDOW=1 the main window asks for an
// alpha channel, without it nothing is different. It never becomes a layered window, whatever is done with it.
const assert=require('node:assert/strict');
const {setTimeout:delay}=require('node:timers/promises');
const withNative=require('./native_pages_browser.cjs');

(async()=>{
    const before=process.env.TIGEREST_COMPOSED_WINDOW;
    try{
        for(const on of [false,true]){
            if(on)process.env.TIGEREST_COMPOSED_WINDOW='1';else delete process.env.TIGEREST_COMPOSED_WINDOW;
            await withNative({'/':{type:'text/html',body:'<!doctype html><title>Composed window</title>'}},async({evaluate,native})=>{
                await evaluate('window.initCompleted.then(()=>true)');
                const looks=async when=>{const {alpha,layered}=(await native.state()).window;assert.deepEqual({alpha,layered},{alpha:on,layered:false},when+(on?' with the trial':' without it'));};
                const set=async(name,value)=>{
                    await evaluate(`window.api.window.set${name}(${value}),true`);
                    for(let i=0;i<60&&await evaluate(`window.api.window.is${name}()`)!==value;i++)await delay(50);
                    assert.equal(await evaluate(`window.api.window.is${name}()`),value,name+' '+value);await delay(200);
                };
                await looks('at the start');
                for(const name of ['AlwaysOnTop','FullScreen'])for(const value of [true,false]){await set(name,value);await looks(name+' '+value);}
                for(const what of ['hide','show']){await native.evaluate(`(hostWindow.${what}(), true)`,'windowChrome');await delay(200);}
                await looks('hidden and shown again');
            },{geometry:'200,120,1000,640'});
        }
        console.log('composed window: all checks passed');
    }finally{if(before===undefined)delete process.env.TIGEREST_COMPOSED_WINDOW;else process.env.TIGEREST_COMPOSED_WINDOW=before;}
})().catch(error=>{console.error(error);process.exitCode=1;});
