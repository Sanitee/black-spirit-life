import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const context=vm.createContext({document:{addEventListener(){},querySelectorAll(){return [];}},window:{location:{hash:''}},URLSearchParams,Intl,URL,console});
vm.runInContext(fs.readFileSync(new URL('../assets/fish_companion/static/app.js',import.meta.url),'utf8'),context);
const run=expression=>vm.runInContext(expression,context);let checks=0;
const check=(expression,expected)=>{assert.equal(run(expression),expected,expression);checks++;};
run(`
 const control=()=>({value:'',textContent:'',hidden:false,classList:{toggle(){},remove(){},add(){}},querySelector(){return {textContent:""}},setAttribute(){},focus(){}});
 for(const key of ['haulHours','haulMinutes','haulStartDate','haulStartTime','haulStartTimeButton','haulStartTimeLabel','haulEndDate','haulEndTime','haulEndTimeButton','haulEndTimeLabel','haulExcludedHours','haulExcludedMinutes','haulDurationCalculated','haulRangePanel','haulRangeCalculated','timePickerBackdrop','timePickerDial']) els[key]=control();
 els.timePickerDial.releasePointerCapture=()=>{};
 state.captureTimeMode='range';
`);
for(const [day,time] of [['2026-02-30','12:00'],['2026-13-01','12:00'],['2026-11-24','24:01'],['2026-11-24','23:60'],['','12:00']]) check(`localDateTime('${day}','${time}')`,null);
check("Boolean(localDateTime('2028-02-29','23:59'))",true);
check('captureTimeDetails().durationMinutes',null);
run("els.haulStartDate.value='2026-11-24';els.haulStartTime.value='21:07'");
check('captureTimeDetails().incomplete',true);
check('captureTimeDetails().focus===els.haulEndTimeButton',true);
run("els.haulEndDate.value='2026-11-25';els.haulEndTime.value='05:17'");
check('captureTimeDetails().durationMinutes',490);
run("els.haulExcludedMinutes.value='10'");
check('captureTimeDetails().durationMinutes',480);
check('captureTimeDetails().excludedMinutes',10);
run("els.haulEndDate.value='2026-11-24';els.haulEndTime.value='20:00'");
check('captureTimeDetails().focus===els.haulEndTimeButton',true);
run("els.haulEndDate.value='2026-12-03';els.haulEndTime.value='05:00'");
check('captureTimeDetails().error.includes(\'7 days\')',true);
run("state.timePicker={target:'start',step:'time',pendingDate:'2026-12-01',hour:8,minute:9,frame:0,pointerId:null};closeTimePicker(false)");
check('els.haulStartDate.value','2026-11-24');
check('els.haulStartTime.value','21:07');
run("state.timePicker={target:'start',step:'time',pendingDate:'2026-12-01',hour:8,minute:9,frame:0,pointerId:null};closeTimePicker(true)");
check('els.haulStartDate.value','2026-12-01');
check('els.haulStartTime.value','08:09');
check('els.haulStartTimeLabel.textContent','08:09');
check('state.timePicker.target','');
run("state.timePicker={target:'end',step:'time',pendingDate:'2026-12-02',hour:9,minute:12,frame:0,pointerId:null};closeTimePicker(true)");
check('els.haulStartTime.value','08:09');
check('els.haulEndTime.value','09:12');
check('els.haulEndTimeLabel.textContent','09:12');
run("state.captureTimeMode='duration';els.haulHours.value='3';els.haulMinutes.value='5'");
check('captureTimeDetails().durationMinutes',185);
check('captureTimeDetails().startedAt',null);
check("fishingDateTimeUi.days('2026-11').length",42);
check("fishingDateTimeUi.days('2026-11')[0].key",'2026-10-26');
check("fishingDateTimeUi.days('2026-11')[41].key",'2026-12-06');
check("fishingDateTimeUi.days('2028-02').some(day=>day.key==='2028-02-29' && !day.outside)",true);
check("fishingDateTimeUi.ticks('hour').length",12);
check("fishingDateTimeUi.ticks('hour')[0].label",'12');
check("fishingDateTimeUi.ticks('minute')[11].value",55);
check("fishingDateTimeUi.angle(354,1,'minute')",366);
check("fishingDateTimeUi.angle(6,59,'minute')",-6);

const handlers = new Map();
const frames = new Map();
let nextFrame = 1;
let captured = null;
let selected = 9;
let advances = 0;
const dial = {
  addEventListener: (name, listener) => handlers.set(name, listener),
  closest: () => dial,
  focus() {},
  getBoundingClientRect: () => ({ left: 0, top: 0, width: 200, height: 200 }),
  setPointerCapture: id => { captured = id; },
  hasPointerCapture: id => captured === id,
  releasePointerCapture: () => { captured = null; },
  classList: {add() {}, remove() {}},
};
context.window.addEventListener = () => {};
context.window.requestAnimationFrame = callback => {
  const id = nextFrame++;
  frames.set(id, callback);
  return id;
};
context.window.cancelAnimationFrame = id => frames.delete(id);
context.dial = dial;
context.clock = {
  stage: () => 'hour',
  value: () => selected,
  select: (_, value) => { selected = value; },
  advance: () => { advances++; },
};
run('bindFishingDial(dial, clock)');
function pointer(name, x, y, id = 1) {
  handlers.get(name)({target: dial, clientX: x, clientY: y, pointerId: id, isPrimary: true, button: 0, preventDefault() {}});
}
pointer('pointerdown', 100, 100);
assert.equal(captured, 1);
assert.equal(selected, 9);
function moveAndPaint(x, y) {
  pointer('pointermove', x, y);
  const [id, callback] = frames.entries().next().value;
  frames.delete(id);
  callback();
}
moveAndPaint(100.5, 100.5);
assert.equal(selected, 9);
moveAndPaint(108, 102);
assert.equal(selected, 3);
moveAndPaint(180, 120);
assert.equal(selected, 3);
pointer('pointermove', 100, 80);
pointer('pointermove', 150, 100);
assert.equal(frames.size, 1);
const [frame, paint] = frames.entries().next().value;
frames.delete(frame);
paint();
assert.equal(selected, 3);
assert.equal(advances, 0);
pointer('pointermove', 190, 50);
pointer('pointerup', 100, 175);
assert.equal(selected, 6);
assert.equal(advances, 1);
assert.equal(frames.size, 0);
assert.equal(captured, null);
pointer('pointerdown', 190, 100);
pointer('pointermove', 200, 100);
pointer('pointercancel', 100, 100);
assert.equal(frames.size, 0);
assert.equal(captured, null);
assert.equal(advances, 1);
context.clock.stage = () => 'minute';
function atMinute(tick) {
  const radians = tick * 2 * Math.PI / 60;
  return [100 + Math.sin(radians) * 85, 100 - Math.cos(radians) * 85];
}
pointer('pointerdown', ...atMinute(59.2));
assert.equal(selected, 59);
for (const [position, expected] of [[59.53,59],[59.68,0],[59.48,0],[59.31,59],[23.8,24],[24.58,24]]) {
  moveAndPaint(...atMinute(position));
  assert.equal(selected, expected);
}
pointer('pointerup', ...atMinute(24.58));
assert.equal(selected, 24);
// A fresh press chooses the nearest tick even inside the previous drag's hold band.
pointer('pointerdown', ...atMinute(24.58));
assert.equal(selected, 25);
pointer('pointerup', ...atMinute(24.58));
console.log(JSON.stringify({checks,dialGesturesPassed:true,syntheticOnly:true,personalDataAccess:false}));
