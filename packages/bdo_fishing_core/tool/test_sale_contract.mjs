// Executes the bundled UI, with an in-memory DOM and no service/profile access.
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';

const script = new URL('../assets/fish_companion/static/app.js', import.meta.url);
const html = fs.readFileSync(new URL('../assets/fish_companion/static/index.html', import.meta.url), 'utf8');
const context = vm.createContext({
  document: { addEventListener() {}, querySelectorAll() { return []; } },
  window: { location: { hash: '' } }, URLSearchParams, Intl, URL, console,
});
vm.runInContext(fs.readFileSync(script, 'utf8'), context);
const run = expression => vm.runInContext(expression, context);
let checks = 0;
function check(expression, expected) {
  assert.equal(run(expression), expected, expression);
  checks++;
}

for (const [text, value] of [['0',0],['1.234',1234],['1.234.567',1234567],['1234',1234],['1 234',1234]]) {
  check(`wholeAmount(${JSON.stringify(text)})`, value);
}
for (const text of ['', '1.23', '1,5', '-1', 'NaN', '1.23.456', '9007199254740992']) {
  check(`Number.isNaN(wholeAmount(${JSON.stringify(text)}))`, true);
}
check('number(1234567)', '1.234.567');
check('number(1234.5,1)', '1.234,5');
check('silver(1234567)', '1,2M');

for (const [rank, level, bonus] of [
  ['Beginner', 1, 5.5], ['Apprentice', 10, 15], ['Skilled', 10, 20],
  ['Professional', 1, 20.5], ['Artisan', 10, 30], ['Master', 30, 45],
  ['Guru', 1, 45.5], ['Guru', 100, 95],
]) check(`bargainBonusFromTradingLevel(${JSON.stringify(rank)}, ${level})`, bonus);
for (const missing of ['null', 'undefined', '""', '"  "', 'NaN', 'Infinity', 'true', '0', '-1', '1.5', '101']) {
  check(`bargainBonusFromTradingLevel('Guru', ${missing})`, 0);
}
check("bargainBonusFromTradingLevel('Master', 31)", 0);
check("bargainBonusFromTradingLevel('Beginner', 11)", 0);
check("bargainBonusFromTradingLevel('toString', 1)", 0);
check("bargainBonusFromTradingLevel(null, 1)", 0);
check('autoFishingDelaySeconds(0)', 180);
check('autoFishingDelaySeconds(30)', 126);
check('autoFishingDelaySeconds(66.67)', 60);
check('autoFishingDelaySeconds(100)', 60);
check('saleProjection(1000, 130, 150, 55)', 5038);
check('saleProjection(1000, 100, 0, 0)', 1000);
run("state.nodes=[{name:'Velia',world:{x:0,z:0}}]");
check("sessionOriginWorld({locationName:'Far from Velia'})", null);
check("sessionOriginWorld({locationName:'Velia'}).exact", false);
run("state.nodes.push({name:'Velia',world:{x:100,z:100}})");
check("sessionOriginWorld({locationName:'Velia'})", null);
run("state.nodes=[{world:{x:0,z:0}}]");
check("sessionOriginWorld({locationName:'Unknown place'})", null);
run("state.nodes=[]");
run(`
  state.map.worldTransform={left:0,top:0,sectorPerPixel:1,positionFactor:1};
  const table={rgb:1,name:'Test event spot',zoneRole:'named-table',center:{x:0,y:0}};
  state.zones=[table];
  state.zoneByRgb.set(1,table);
  state.nodes=[{name:'Far trader',waypointId:1853,world:{x:1470500,z:0}},
    {name:'Local trader',waypointId:1,world:{x:0,z:0}}];
  globalThis.route={locationName:'Old spot label',zoneRgb:1,zoneName:table.name};
`);
check("sessionOriginWorld(route).basis", "table-center");
check("sessionOriginWorld({locationName:'Test event spot'}).basis", "table-center");
check("sessionOriginWorld({zoneRgb:1,zoneName:'Somewhere else'})", null);
check("sessionOriginWorld({...route,point:{x:1470500,y:0}}).exact", true);
check("saleOffersFor(route)[0].distance", 100);
check("saleOffersFor(route).find(x=>x.name==='Local trader').distance", 0);
check("saleOffersFor({...route,sale:{destination:'Far trader',distanceBonusPercent:0}})[0].distance", 100);
check("saleOffersFor({...route,sale:{destination:'Local trader',distanceBonusPercent:55}})[0].distance", 0);
check("saleOffersFor({...route,sale:{details:{traders:[{name:'Far trader',distance:0,quotes:{1:117}}]}}})[0].distance", 100);
check("saleOffersFor({...route,sale:{details:{traders:[{name:'Far trader',distance:0,quotes:{1:117}}]}}})[0].quotes[1]", 117);
check("saleOffersFor({...route,point:{x:1470500,y:0},sale:{destination:'Far trader',distanceBonusPercent:100}})[0].distance", 0);
check("saleOffersFor({locationName:'Unknown',sale:{destination:'Far trader',distanceBonusPercent:0}})[0].distance", null);
check("saleOffersFor({locationName:'Unknown',sale:{destination:'Far trader',distanceBonusPercent:65}})[0].distance", 65);
check("distanceBonusBetween({x:0,z:0},{world:{x:3000000,z:0}})", 150);
run(`
  state.saleOriginReference=[
    {rgb:2,name:'Old event beach',x:147050,z:0},
    {rgb:3,name:'Test event spot',x:294100,z:0}
  ];
`);
check("sessionOriginWorld({locationName:' Old  Event Beach ',zoneRgb:1}).x", 147050);
check("sessionOriginWorld({locationName:'Test event spot',zoneRgb:3}).x", 0);
check("sessionOriginWorld({locationName:'Old event beach',zoneName:'Test event spot',zoneRgb:1})", null);
check("sessionOriginWorld({locationName:'Old event beach',point:{x:123,y:40}}).x", 123);
run("state.map.worldTransform=null");
check("sessionOriginWorld({locationName:'Old event beach',point:{x:123,y:40}}).x", 147050);
check("sessionOriginWorld({locationName:'South of Old event beach'})", null);
check("saleOriginChoices(namedSaleSpots())[0].places.length", 2);
run("state.nodes=[]");
assert.match(run("sellingTraderOptions('Old town & trader')"), /Old town &amp; trader/);
checks++;
run(`
  globalThis.savedRender=renderSaleOffers;
  globalThis.savedClock=renderSaleClock;
  renderSaleOffers=()=>{};
  renderSaleClock=()=>{};
  const stub=()=>({classList:{toggle(){},remove(){}},setAttribute(){},focus(){},dataset:{}});
  for(const key of ['saleClose','saleModal','saleFinalAmount','saleDelete','saleBackdrop']) els[key]=stub();
  state.sessions=[{id:'old',items:[],sale:{destination:'Old town & trader',
    distanceBonusPercent:123,bargainBonusPercent:12.5,finalAmount:12345,
    marketPercent:90,soldAt:'2026-11-01T10:00:00Z'}}];
  openSalePlanner('old');
`);
check("state.salePlanner.offers[0].name", 'Old town & trader');
check("state.salePlanner.offers[0].distance", 123);
check("saleBargainBonus(salePlannerSession())", 12.5);
check("els.saleFinalAmount.value", '12.345');
// An actual receipt can be edited. A different haul must start empty, even
// after recording an estimate. Neither silver field should offer past values.
for (const id of ['saleFinalAmount', 'haulSoldAmount']) {
  const field = html.match(new RegExp(`<input\\b[^>]*\\bid="${id}"[^>]*>`))?.[0];
  assert.match(field, /\sautocomplete="off"/);
  checks++;
}
run(`
  state.sessions.push({...state.sessions[0], id:'new', sale:null});
  state.nodes=[{name:'Test trader',waypointId:1,world:{x:0,z:0}}];
  openSalePlanner('new');
`);
check("els.saleFinalAmount.value", '');
run("els.saleFinalAmount.value='42'; state.sessions[0].sale.details={kind:'estimated'}; openSalePlanner('old'); state.nodes=[]");
check("els.saleFinalAmount.value", '');
run('renderSaleOffers=savedRender; renderSaleClock=savedClock');
run(`globalThis.synthetic = {
  id:'synthetic-sale', tradingRank:'Guru', tradingLevel:100,
  items:[{itemId:1,name:'Test fish A',count:2,unitPrice:100},
         {itemId:2,name:'Test fish B',count:3,unitPrice:200}],
  sale:{bargainBonusPercent:50}
};`);
check('saleBargainBonus(synthetic)', 50);
check('saleOfferTotal(synthetic, {distance:100, quotes:{1:130,2:80}})', 2220);
run('synthetic.sale.bargainBonusPercent=0');
check('saleBargainBonus(synthetic)', 0);
check('saleOfferTotal(synthetic, {distance:100, quotes:{1:130,2:80}})', 1480);
run('delete synthetic.sale');
check('saleBargainBonus(synthetic)', 95);
run(`
  globalThis.sent=[]; globalThis.notices=[];
  request=async (url, options)=>{sent.push({url,payload:JSON.parse(options.body)});};
  loadSessions=async()=>{}; closeSalePlanner=()=>{}; renderJournal=()=>{};
  showToast=message=>notices.push(message);
  Object.assign(els, {saleFinalAmount:{value:'123.456',focus(){}},saleSave:{disabled:false},
    saleEstimate:{disabled:false},saleDelete:{disabled:false}});
  state.sessions=[synthetic];
  state.salePlanner={sessionId:synthetic.id,date:'2026-11-02',hour:12,minute:0,
    offers:[{name:'Synthetic destination',distance:100}],
    picks:new Map([['1',{trader:'Synthetic destination',distance:100,percentage:130}],['2',{trader:'Synthetic destination',distance:100,percentage:80}]]),
    quotes:new Map([['Synthetic destination',{1:130,2:80}]])};
`);
for (const bonus of [0,12.5,50]) {
  run(`synthetic.sale={bargainBonusPercent:${bonus}}`);
  await run('saveRecordedSale("actual")');
  check('sent.at(-1).payload.bargainBonusPercent', bonus);
  check('sent.at(-1).payload.finalAmount', 123456);
  check('els.saleSave.disabled', false);
}
run("sent.length=0; els.saleFinalAmount.value='0'");
await run('saveRecordedSale("actual")');
check('sent.length', 0);
await run('saveRecordedSale("estimated")');
check('sent.at(-1).payload.details.kind', 'estimated');
check('sent.at(-1).payload.finalAmount', 2220);
run(`
  sent.length=0;
  state.salePlanner.offers[0].distance=null;
  for (const route of state.salePlanner.picks.values()) route.distance=null;
`);
check('saleAmounts(synthetic, sessionCatches(synthetic)).total', null);
check('saleAmounts(synthetic, sessionCatches(synthetic)).offer', 740);
await run('saveRecordedSale("estimated")');
check('sent.length', 0);
run("els.saleFinalAmount.value='123.456'");
await run('saveRecordedSale("actual")');
check('sent.at(-1).payload.details.traders[0].distance', 0);
check('sent.at(-1).payload.finalAmount', 123456);
run(`
  synthetic.items=[{itemId:1,name:'Large catch',count:100,unitPrice:1000},
    {itemId:2,name:'At boundary',count:1,unitPrice:1000},
    {itemId:3,name:'Over boundary',count:1,unitPrice:1000}];
  synthetic.sale={bargainBonusPercent:0};
  state.salePlanner={sessionId:synthetic.id,planMode:'convenient',planMarket:'EU:serendia:1',picks:new Map(),
    availableOffers:[{name:'Bukpo',distance:0}],
    market:{region:'EU',group:'Serendia',channel:1,records:new Map([['EU:serendia',
      [100,85,84].map((percentage,i)=>({channel:1,trader:'Bukpo',itemId:i+1,percentage})).concat(
      [70,100,100].map((percentage,i)=>({channel:2,trader:'Bukpo',itemId:i+1,percentage}))) ]])}};
  applySalePlan(sessionCatches(synthetic));
`);
check("state.salePlanner.picks.get('1').channel.channel",1);
check("state.salePlanner.picks.get('2').channel.channel",1);
check("state.salePlanner.picks.get('3').channel.channel",2);
run("state.salePlanner.market.channel=2; applySalePlan(sessionCatches(synthetic))");
check("state.salePlanner.picks.get('2').channel.channel",1);
run("state.salePlanner.planMode='profit'; applySalePlan(sessionCatches(synthetic))");
check("state.salePlanner.picks.get('2').channel.channel",2);
check("state.salePlanner.picks.get('3').percentage",100);
run("state.salePlanner.planMode='manual'; state.salePlanner.market.channel=1; applySalePlan(sessionCatches(synthetic))");
check("state.salePlanner.picks.get('2').channel.channel",2);
check('saleQuoteFor({quotes:{}},synthetic.items[0])',null);
check('saleQuoteFor({quotes:{1:100}},synthetic.items[0])',100);
run(`state.salePlanner.picks.clear();
  state.salePlanner.market.records.get('EU:serendia').forEach(record=>{if(record.itemId===3)record.percentage=null;});
  state.salePlanner.planMode='convenient'; applySalePlan(sessionCatches(synthetic));`);
check("state.salePlanner.picks.has('3')",false);
check('saleAmounts(synthetic,synthetic.items).total',null);
check('saleCandidateRoutes(sessionCatches(synthetic)[2]).length',0);
run("state.salePlanner.market.region='NA'; state.salePlanner.picks.clear()");
check('saleCandidateRoutes(sessionCatches(synthetic)[0]).length',0);
run(`
  synthetic.items = [
    {itemId:1,name:'Blue Bat Star',count:12,unitPrice:16000000},
    {itemId:2,name:'Silver Beltfish',count:4,unitPrice:80000000},
    {itemId:3,name:'Yellow Corvina',count:45,unitPrice:8000000}
  ];
  const quotes = [
    {trader:'Bukpo',itemId:1,percentage:123}, {trader:'Bukpo',itemId:2,percentage:128},
    ...[125,130,130].map((percentage,i)=>({trader:'Unjongga Street',itemId:i+1,percentage}))
  ].map(row=>({...row,group:'Serendia',channel:3}));
  const places = [
    {name:'Bukpo',distance:150,world:{x:4000000,z:1000}},
    {name:'Unjongga Street',distance:141,world:{x:3600000,z:0}}
  ];
  const recalculate = mode => {state.salePlanner.planMode=mode; applySalePlan(sessionCatches(synthetic));};
  Object.assign(state.salePlanner,{availableOffers:places,travelOrigin:{x:0,z:0},
    market:{region:'EU',group:'Serendia',channel:3,records:new Map([['EU:serendia',quotes]])}});
  recalculate('convenient');`);
check("[...state.salePlanner.picks.values()].every(r=>r.trader==='Unjongga Street' && r.channel.channel===3)",true);
check("state.salePlanner.picks.size",3);
run("globalThis.preview = compareSalePlans(sessionCatches(synthetic))");
check("preview.convenient.total", Math.round(192e6*1.25*2.41)+Math.round(320e6*1.30*2.41)+Math.round(360e6*1.30*2.41));
check("preview.profit.total", Math.round(192e6*1.23*2.5)+Math.round(320e6*1.28*2.5)+Math.round(360e6*1.30*2.41));
check("saleAmounts(synthetic,sessionCatches(synthetic)).total",run("preview.convenient.total"));
run("recalculate('profit')");
check("saleAmounts(synthetic,sessionCatches(synthetic)).total",run("preview.profit.total"));
check("[...state.salePlanner.picks.values()].map(r=>r.trader).join(',')",'Bukpo,Bukpo,Unjongga Street');
run("places[1].distance=150; quotes.push({...quotes[0],itemId:3,percentage:130}); quotes[0].percentage=130; recalculate('convenient')");
check("state.salePlanner.picks.get('1').trader",'Unjongga Street');
run("state.salePlanner.travelOrigin={x:5000000,z:0}; recalculate('convenient')");
check("[...state.salePlanner.picks.values()].every(r=>r.trader==='Bukpo')",true);
run("quotes.find(r=>r.itemId===2 && r.trader==='Bukpo').percentage=50; recalculate('convenient')");
check("state.salePlanner.picks.get('2').trader",'Unjongga Street');
run("for(const r of quotes.filter(r=>r.itemId===3)) r.percentage=null; recalculate('convenient')");
check("state.salePlanner.picks.has('3')",false);
check("state.salePlanner.picks.size",2);
run("state.salePlanner.planMode='manual'; state.salePlanner.picks.delete('2'); applySalePlan(sessionCatches(synthetic))");
check("state.salePlanner.picks.size",1);
check("compareSalePlans(sessionCatches(synthetic)).profit.picks.size",2);
run("for(const r of quotes) r.percentage=null");
check("compareSalePlans(sessionCatches(synthetic)).convenient.picks.size",0);
assert.match(html, /id="saleTitle">Selling/);
assert.match(html, /id="saleTraders"/);
assert.match(html, /Record estimated sale/);
assert.doesNotMatch(fs.readFileSync(script, 'utf8'), />Fish tank value</);
checks += 4;
console.log(JSON.stringify({syntheticOnly:true,checks,personalDataAccess:false}));
