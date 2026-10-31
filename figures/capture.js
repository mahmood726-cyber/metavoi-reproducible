'use strict';
// Node 24, no npm dependencies. Run only after the manager generates W_summary.
const fs = require('node:fs');
const path = require('node:path');
const net = require('node:net');
const {spawn} = require('node:child_process');
const {createHash} = require('node:crypto');
const {pathToFileURL} = require('node:url');
const root = path.resolve(__dirname, '..');
const page = path.join(root, 'app/fixed/metavoi.html');
const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
const fields = {theta:'inp-theta', se:'inp-se', tau2:'inp-tau2', k:'inp-k', withinVar:'inp-within-var',
  mcid:'inp-mcid', population:'inp-pop', horizon:'inp-horizon', cost:'inp-cost', discount:'inp-discount'};
const cardIds = ['decision-stats','evpi-stats','evsi-stats','evsi-verdict','dominance-stats','entropy-stats','bootstrap-stats'];
let child, socket, launchError;
function cleanup() {
  if (socket) socket.close();
  if (child && child.exitCode === null && child.pid) {
    try { process.kill(child.pid); } catch (error) { if (error.code !== 'ESRCH') throw error; }
  }
}
for (const signal of ['SIGINT','SIGTERM']) process.once(signal, () => { cleanup(); process.exit(1); });
async function freePort() {
  const server = net.createServer();
  await new Promise((resolve, reject) => { server.once('error', reject); server.listen(0, '127.0.0.1', resolve); });
  const port = server.address().port;
  await new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
  return port;
}
async function connect(url) {
  socket = new WebSocket(url);
  await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('CDP connection timeout')), 10000);
    socket.addEventListener('open', () => { clearTimeout(timer); resolve(); }, {once:true});
    socket.addEventListener('error', () => { clearTimeout(timer); reject(new Error('CDP connection error')); }, {once:true});
  });
  let id = 0;
  const pending = new Map();
  const fail = () => { for (const p of pending.values()) { clearTimeout(p.timer); p.reject(new Error('CDP disconnected')); } pending.clear(); };
  socket.addEventListener('close', fail);
  socket.addEventListener('error', fail);
  socket.addEventListener('message', event => {
    const msg = JSON.parse(event.data), p = pending.get(msg.id);
    if (!p) return;
    pending.delete(msg.id); clearTimeout(p.timer);
    if (msg.error) p.reject(new Error(JSON.stringify(msg.error))); else p.resolve(msg.result);
  });
  return (method, params = {}) => new Promise((resolve, reject) => {
    const request = ++id;
    const timer = setTimeout(() => { pending.delete(request); reject(new Error('CDP timeout: ' + method)); }, 120000);
    pending.set(request, {resolve,reject,timer}); socket.send(JSON.stringify({id:request,method,params}));
  });
}
async function main() {
  if (Number(process.versions.node.split('.')[0]) !== 24) throw new Error('Node 24 required');
  const runs = JSON.parse(fs.readFileSync(path.join(root,'corpus/study_runs.json'),'utf8'));
  const matches = runs.filter(run => run.id === 'W_summary');
  if (matches.length !== 1 || matches[0].mode !== 'summary') throw new Error('Expected unique W_summary summary run');
  const run = matches[0];
  if (Object.keys(fields).some(k => !Object.hasOwn(run.inputs,k))) throw new Error('Incomplete W_summary inputs');
  const bytes = fs.readFileSync(page), pageHash = createHash('sha256').update(bytes).digest('hex');
  const chartIds = [...bytes.toString('utf8').matchAll(/Plotly\.newPlot\("([^"]+)"/g)].map(m => m[1]);
  if (!chartIds.length || new Set(chartIds).size !== chartIds.length) throw new Error('Unexpected chart inventory');
  const started = new Date().toISOString();
  const port = await freePort(), profile = path.join(__dirname,'.edge-profile');
  fs.mkdirSync(profile,{recursive:true}); fs.mkdirSync(path.join(__dirname,'png'),{recursive:true});
  const edge = process.env.EDGE || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
  child = spawn(edge, ['--headless=new',`--remote-debugging-port=${port}`,'--remote-debugging-address=127.0.0.1',
    `--user-data-dir=${profile}`,'--window-size=1400,1000','--no-first-run','--no-default-browser-check','about:blank'],
    {windowsHide:true,stdio:'ignore'});
  child.once('error', error => { launchError = error; });
  let target;
  for (let n=0;n<120;n++) {
    if (launchError) throw launchError;
    if (child.exitCode !== null) throw new Error('Edge exited before CDP was available');
    try {
      const response = await fetch(`http://127.0.0.1:${port}/json/list`,{signal:AbortSignal.timeout(1000)});
      target = (await response.json()).find(t => t.type === 'page');
      if (target) break;
    } catch { /* Edge startup: retry until deadline. */ }
    await pause(250);
  }
  if (!target) throw new Error('Edge debugging endpoint unavailable');
  const cdp = await connect(target.webSocketDebuggerUrl);
  const evaluate = async expression => {
    const value = await cdp('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});
    if (value.exceptionDetails) throw new Error('Page evaluation failed: ' + JSON.stringify(value.exceptionDetails));
    return value.result.value;
  };
  const poll = async (expression, label) => {
    const deadline = Date.now()+180000;
    while (Date.now()<deadline) { if (await evaluate(expression)) return; await pause(250); }
    throw new Error('Timed out waiting for '+label);
  };
  const version = await cdp('Browser.getVersion');
  await cdp('Page.enable'); await cdp('Runtime.enable');
  await cdp('Emulation.setDeviceMetricsOverride',{width:1400,height:1000,deviceScaleFactor:3,mobile:false});
  await cdp('Page.navigate',{url:pathToFileURL(page).href});
  await poll(`document.readyState === 'complete' && typeof Plotly !== 'undefined' && !!document.getElementById('btnCompute')`, 'page and Plotly CDN');
  await evaluate(`(() => {
    const toggle=document.getElementById('inputToggle');
    if(toggle.getAttribute('aria-checked')==='true') toggle.click();
    const fields=${JSON.stringify(fields)}, inputs=${JSON.stringify(run.inputs)};
    for(const [key,id] of Object.entries(fields)) {
      const el=document.getElementById(id); if(!el) throw new Error('Missing '+id);
      el.value=String(inputs[key]); el.dispatchEvent(new Event('input',{bubbles:true})); el.dispatchEvent(new Event('change',{bubbles:true}));
    }
    document.getElementById('report-json').textContent='';
    document.getElementById('btnCompute').click();
  })()`);
  await poll(`document.getElementById('report-json').textContent.trim().startsWith('{') &&
    document.querySelectorAll('.js-plotly-plot').length === ${chartIds.length} &&
    ${JSON.stringify(chartIds)}.every(id => {const el=document.getElementById(id);return el && el._fullLayout && el.querySelector('.main-svg');})`, 'report and all Plotly charts');
  const captured = await evaluate(`({report_json_text:document.getElementById('report-json').textContent,
    stat_cards:Array.from(document.querySelectorAll('.stat-card'),el=>el.textContent),
    card_texts:Object.fromEntries(${JSON.stringify(cardIds)}.map(id=>[id,document.getElementById(id).textContent]))})`);
  JSON.parse(captured.report_json_text);
  const figures=[];
  for(const [name,tab] of [['fig1','tab-decision'],['fig2','tab-evpi'],['fig3','tab-evsi']]) {
    const box=await evaluate(`(async()=>{
      const tab=document.getElementById(${JSON.stringify(tab)});tab.click();
      const panel=document.getElementById(tab.getAttribute('aria-controls'));
      await Promise.all(Array.from(panel.querySelectorAll('.js-plotly-plot'),el=>Plotly.Plots.resize(el)));
      await document.fonts.ready;
      await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)));
      const b=panel.getBoundingClientRect();
      if(b.width<=0||b.height<=0) throw new Error('Empty panel');
      return {x:b.left+scrollX,y:b.top+scrollY,width:b.width,height:b.height,scale:1};
    })()`);
    const shot=await cdp('Page.captureScreenshot',{format:'png',fromSurface:true,captureBeyondViewport:true,clip:box});
    fs.writeFileSync(path.join(__dirname,'png',name+'.png'),Buffer.from(shot.data,'base64'));
    figures.push({file:'figures/png/'+name+'.png',tab,clip:box,timestamp:new Date().toISOString()});
  }
  fs.writeFileSync(path.join(__dirname,'capture_log.json'),JSON.stringify({id:run.id,edge_version:version,page_sha256:pageHash,
    inputs:run.inputs,started,completed:new Date().toISOString(),device_scale_factor:3,chart_count:chartIds.length,...captured,figures},null,2)+'\n');
  console.log('Captured fig1, fig2, fig3 and figures/capture_log.json');
}
main().catch(error => { console.error('CAPTURE FAIL: '+error.message); process.exitCode=1; }).finally(cleanup);
