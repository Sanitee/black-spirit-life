// Execute the shipped script with in-memory fixtures; no personal data/service.
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
const context=vm.createContext({document:{addEventListener(){},querySelectorAll(){return[];}},window:{location:{hash:''}},URLSearchParams,URL,Intl,console});
vm.runInContext(fs.readFileSync(new URL('../assets/fish_companion/static/app.js',import.meta.url),'utf8'),context);
const run=source=>vm.runInContext(source,context);
let checks=0;
function check(expression,expected){assert.deepEqual(JSON.parse(JSON.stringify(run(expression))),expected,expression);checks++;}
run(`const estimateRow={isFish:true,catchMethods:['rod'],sourceEntries:[{pool:'Rare',state:'known',rate:'100%'}]};
const estimatePool={label:'Rare',catchMethods:['rod'],normalizedDropRateText:'3.79%',normalizedDropRateState:'known'};
const estimate=(row=estimateRow,groups=[estimatePool],method='rod')=>defaultCatchEstimate(row,groups,method);`);
check('estimate()', '3.79%');
check("estimate({...estimateRow,sourceEntries:[{pool:'Rare',state:'known',rate:'0.01%'}]})", '<0.01%');
check("estimate(estimateRow,[estimatePool],'harpoon')", null);
check("estimate(estimateRow,[{...estimatePool,conditionText:'Mastery > 1199'}])", null);
check("estimate(estimateRow,[{...estimatePool,normalizedDropRateState:'unknown'}])", null);
check('estimate({...estimateRow,sourceEntries:[...estimateRow.sourceEntries,...estimateRow.sourceEntries]})', null);
run(`const fishFixtures=[
 {itemId:1,name:'Blue Fish',methods:['rod'],price:20},
 {itemId:2,name:'Silver Fish',methods:['rod','harpoon'],price:40},
 {itemId:3,name:'Cloaking Shark',methods:['rod'],price:10},
 {itemId:4,name:'No table fish',methods:['rod'],price:null},
 {itemId:5,name:'Junk',methods:['rod'],isFish:false},
];
const coast={rgb:100,name:'Coast',active:true,zoneRole:'named-table',center:{x:4,y:5},items:[
 {itemId:1,method:'rod',isFish:true}, {itemId:1,method:'rod',isFish:true,grade:'Prize'},
 {itemId:2,method:'rod',isFish:true}, {itemId:2,method:'harpoon',isFish:true},
 {itemId:5,method:'rod',isFish:false},
]};
const sea={rgb:200,name:'Open sea',active:true,zoneRole:'named-table',center:{x:20,y:25},items:[{itemId:1,method:'rod',isFish:true},{itemId:3,method:'rod',isFish:true}]};
const absent={rgb:300,name:'Unmapped source area',active:true,zoneRole:'named-table',center:null,items:[{itemId:2,method:'rod',isFish:true}]};`);
check(`groupMapFish([coast,sea],fishFixtures,'rod').map(f=>[f.itemId,f.areas.map(a=>a.rgb)])`,[[1,[100,200]],[2,[100]],[3,[200]]]);
check(`groupMapFish([coast,coast,sea],fishFixtures,'rod').find(f=>f.itemId===1).areas.length`,2);
check(`groupMapFish([coast,sea],fishFixtures,'harpoon').map(f=>[f.itemId,f.areas.map(a=>a.rgb)])`,[[2,[100]]]);
check(`groupMapFish([coast,sea],fishFixtures,'rod','blue').map(f=>f.itemId)`,[1]);
check(`groupMapFish([coast,sea],fishFixtures,'rod','Coast').map(f=>[f.itemId,f.areas.map(a=>a.rgb)])`,[[1,[100]],[2,[100]]]);
check(`groupMapFish([coast,sea],fishFixtures,'rod','1').map(f=>[f.itemId,f.areas.length])`,[[1,2]]);
check(`groupMapFish([coast,sea],fishFixtures,'rod','BLUE FISH').map(f=>f.itemId)`,[1]);
check(`groupMapFish([coast,sea],fishFixtures,'rod','Cloaking-Shark').map(f=>[f.itemId,f.areas.map(a=>a.rgb)])`,[[3,[200]]]);
check(`groupMapFish([coast,sea],fishFixtures,'rod','No table fish').map(f=>[f.itemId,f.areas.length])`,[[4,0]]);
check(`groupMapFish([coast,sea],fishFixtures,'harpoon','Blue Fish').map(f=>[f.itemId,f.areas.length])`,[[1,0]]);
check(`groupMapFish([coast],fishFixtures,'rod','',true).map(f=>f.itemId)`,[1,2,3,4]);
check(`groupMapFish([coast],fishFixtures,'rod','',false).map(f=>f.itemId)`,[1,2]);
check(`groupMapFish([{...sea,active:false}],fishFixtures,'rod').length`,0);
check(`groupMapFish([{...sea,zoneRole:'out-of-bounds'}],fishFixtures,'rod').length`,0);
check(`groupMapFish([absent],fishFixtures,'rod').map(f=>[f.itemId,f.areas.length])`,[[2,1]]);
check(`mapAreaHasLocation(absent)`,false);
check(`mapAreaHasLocation({...coast,center:{x:NaN,y:2}})`,false);
check(`mapAreaHasLocation({...coast,center:{x:0,y:0}})`,true);
run(`state.mapFishGroups=groupMapFish([coast,sea,absent],fishFixtures,'rod');state.mapFishItemId=1;`);
check(`mapHighlightZones().map(zone=>zone.rgb)`,[100,200]);
run(`state.selectedZone=sea;`);
check(`mapHighlightZones().map(zone=>zone.rgb)`,[200]);
run(`state.selectedPoint={x:1,y:1};`);
check(`mapHighlightZones().length`,0);
run(`state.selectedPoint=null;state.selectedZone=null;state.mapFishItemId=2;`);
check(`mapHighlightZones().map(zone=>zone.rgb)`,[100]);
run(`state.mapFishItemId=null;`);
check(`mapHighlightZones().length`,0);

// Bundled data exercises duplicate grade/pool rows without inventing fixtures.
const bundle=JSON.parse(fs.readFileSync(new URL('../assets/fish_companion/data/cache/derived-index.v1.json',import.meta.url),'utf8')).payload;
context.publicZones=bundle.zones;context.publicFish=bundle.fish;
run(`state.mapFishGroups=groupMapFish(publicZones,publicFish,'rod');`);
check(`state.mapFishGroups.filter(f=>f.name==='Silver Beltfish').length`,1);
check(`state.mapFishGroups.find(f=>f.name==='Silver Beltfish').areas.length`,3);
check(`state.mapFishGroups.find(f=>f.name==='Blue Bat Star').areas.length`,32);
check(`state.mapFishGroups.find(f=>f.name==='Blue Bat Star').areas.filter(a=>a.name.startsWith('Altinova')).map(a=>a.name).sort()`,['Altinova (Event Spot)','Altinova Sea - Coast','Altinova Sea - Depth 1','Altinova Sea - Depth 2','Altinova Sea - Depth 3','Altinova Sea - Depth 4']);
check(`state.mapFishGroups.some(f=>f.itemId===40218)`,false);
check(`state.mapFishGroups.every(f=>new Set(f.areas.map(a=>a.rgb)).size===f.areas.length)`,true);
run(`state.fishById=new Map(publicFish.map(fish=>[Number(fish.itemId),fish]));state.mapGrades=new Set();`);
check(`publicFish.every(fish=>mapFishGradeMatches(fish))`,true);
check(`mapFishGradeMatches({itemId:999999,grade:'Rare',isFish:false})`,false);
for (const grade of ['grade-general','grade-high-quality','grade-rare','grade-prize']) {
  context.gradeUnderTest=grade;
  run(`state.mapGrades=new Set([gradeUnderTest]);`);
  check(`publicFish.filter(fish=>mapFishGradeMatches(fish)).length>0`,true);
  check(`publicFish.filter(fish=>mapFishGradeMatches(fish)).every(fish=>itemGradeClass(fish.grade)===gradeUnderTest)`,true);
  check(`groupMapFish(publicZones,publicFish,'rod').filter(fish=>mapFishGradeMatches(fish)).every(fish=>itemGradeClass(fish.grade)===gradeUnderTest)`,true);
}
run(`state.mapGrades=new Set(['grade-general','grade-prize']);`);
check(`publicFish.filter(fish=>mapFishGradeMatches(fish)).length`,publicFishCount(['General','Prize']));
check(`mapFishGradeMatches({itemId:8452,grade:'Prize'})`,false);
check(`mapFishGradeMatches({itemId:999999,grade:'red'})`,true);
check(`mapFishGradeMatches({itemId:999999,grade:'Blue'})`,false);
run(`state.mapGrades.clear();`);
check(`publicFish.filter(fish=>mapFishGradeMatches(fish)).length`,bundle.fish.length);

// The requested symbols come from the original game's Fishing UI texture.
const html=fs.readFileSync(new URL('../assets/fish_companion/static/index.html',import.meta.url),'utf8');
const buttons=[...html.matchAll(/data-map-grade="([^"]+)"[^>]*><span class="map-fish-glyph"/g)];
assert.equal(buttons.length,4);checks++;
const atlas=fs.readFileSync(new URL('../assets/fish_companion/static/fishing-grades.png',import.meta.url));
assert.equal(atlas.readUInt32BE(16),370);assert.equal(atlas.readUInt32BE(20),48);
assert.equal(createHash('sha256').update(atlas).digest('hex'),'46dc76a867b53ca89032f37b095ef788e6bd7af13e5d9e1393d6bdfd5a08f93c');checks++;
const css=fs.readFileSync(new URL('../assets/fish_companion/static/app.css',import.meta.url),'utf8');
for (const [grade,normal,selected] of [['grade-general',47,231],['grade-high-quality',93,277],['grade-rare',139,323],['grade-prize',93,93]]) {
  assert(buttons.some(button=>button[1]===grade));
  assert(css.includes(`[data-map-grade="${grade}"] { --fish-normal-x: -${normal}px; --fish-selected-x: -${selected}px; }`));checks++;
}
console.log(`PASS ${checks} fish grouping, grade filters, original artwork, search, method, unavailable-location and highlight checks`);

function publicFishCount(grades){return bundle.fish.filter(fish=>grades.includes(fish.grade)).length;}
