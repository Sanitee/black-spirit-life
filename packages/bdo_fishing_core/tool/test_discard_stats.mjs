// Real bundled calculations, synthetic sessions only.
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const context=vm.createContext({document:{addEventListener(){},querySelectorAll(){return [];}},window:{location:{hash:''}},URLSearchParams,Intl,URL,console});
vm.runInContext(fs.readFileSync(new URL('../assets/fish_companion/static/app.js',import.meta.url),'utf8'),context);
const run=expression=>vm.runInContext(expression,context);
let checks=0;
function check(expression,expected){assert.equal(run(expression),expected,expression);checks++;}
run(`
 for(const key of ['statsProfile','statsStyle','statsEquipment','statsMastery','statsResource']) els[key]={value:'all'};
 els.statsDetail={innerHTML:''};state.method.stats='rod';
 const base={method:'rod',style:'afk',zoneRgb:123,zoneName:'Test sea',locationName:'Test beach',durationMinutes:60};
 const fish=(id,count,grade)=>({itemId:id,name:'Test fish '+id,count,price:100,grade});
 state.sessions=[
   {...base,id:'all',keepFrom:'all',catches:[fish(1,1,'Prize'),fish(2,3,'Rare')]},
   {...base,id:'red',keepFrom:'red',catches:[fish(1,8,'Prize')]},
   {...base,id:'untimed',keepFrom:'red',durationMinutes:null,catches:[fish(1,100,'Prize')]},
   {...base,id:'yellow',keepFrom:'yellow',catches:[fish(1,2,'Prize'),fish(2,6,'Rare')]},
   {...base,id:'old',catches:[fish(1,5,'Prize')]},
 ];
 globalThis.spots=buildPersonalStats();
 globalThis.red=spots.find(spot=>spot.keepFrom==='red');
 globalThis.all=spots.find(spot=>spot.keepFrom==='all');
`);
check('spots.length',4);
check('red.totalFish',108);
check('red.fishPerHour',8);
check('red.hoursPer100',12.5);
check('red.canCompareGrades',false);
check("red.grades.find(grade=>grade.key==='red').percentage",null);
check("red.grades.find(grade=>grade.key==='yellow').percentage",null);
check('all.totalFish',4);
check('all.canCompareGrades',true);
check("all.grades.find(grade=>grade.key==='red').percentage",25);
check("all.grades.find(grade=>grade.key==='yellow').percentage",75);
for(const policy of ['red','yellow','unknown']){
 run(`renderStatsDetail(spots.find(spot=>spot.keepFrom==='${policy}'))`);
 check("els.statsDetail.innerHTML.includes('grade-focus-card')",false);
 check("els.statsDetail.innerHTML.includes('grade-composition')",false);
 check("els.statsDetail.innerHTML.includes('stats-kept-list')",true);
 check("els.statsDetail.innerHTML.includes('Kept / hour')",true);
}
run('renderStatsDetail(all)');
check("els.statsDetail.innerHTML.includes('25%')",true);
check("els.statsDetail.innerHTML.includes('75%')",true);
check("els.statsDetail.innerHTML.includes('Catch composition')",true);
check("captureKeepFrom({keep_from:'red'})",'red');
check("captureKeepFrom({keepFrom:'unexpected'})",'unknown');
check("captureKeepFrom({})",'unknown');
check("captureKeepFrom({keepFrom:'all'})",'all');
check("keepFromLabel('red')",'Red only');
console.log(JSON.stringify({checks,syntheticOnly:true,personalDataAccess:false}));
