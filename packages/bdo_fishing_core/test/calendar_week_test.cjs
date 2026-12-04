const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
process.env.TZ='Europe/Vienna';
const source=fs.readFileSync(path.join(__dirname,'../assets/fish_companion/static/app.js'),'utf8');
const code=source.slice(source.indexOf('const calendarMonthLabel ='),source.indexOf('function calendarSaleEntries()'));
const {calendarDate,calendarWeekRange,calendarWeekTitle}=new Function(code+'return {calendarDate,calendarWeekRange,calendarWeekTitle};')();
const key=date=>`${date.getFullYear()}-${String(date.getMonth()+1).padStart(2,'0')}-${String(date.getDate()).padStart(2,'0')}`;
test('weeks use local Monday–Sunday across month, year and daylight-saving boundaries',()=>{
 for(const [input,start,end] of [
  ['2026-11-22','2026-11-16','2026-11-22'],
  ['2026-11-30','2026-11-30','2026-12-06'],
  ['2027-01-01','2026-12-28','2027-01-03'],
  ['2026-03-29','2026-03-23','2026-03-29'],
  ['2026-10-25','2026-10-19','2026-10-25'],
 ]){
  const date=new Date(input+'T02:30:00'),before=+date,range=calendarWeekRange(date);
  assert.deepEqual([key(range.start),key(range.end)],[start,end]);
  assert.equal(range.start.getHours(),12);assert.equal(range.end.getHours(),12);
  assert.equal(+date,before);
 }
});
test('seven-day navigation retains the local weekday and wall time across DST',()=>{
 for(const input of ['2026-03-22','2026-10-18']){
  const before=new Date(input+'T12:00:00'),next=calendarDate(before,7);
  assert.equal(next.getDay(),before.getDay());assert.equal(next.getHours(),12);
  assert.equal(key(calendarDate(next,-7)),input);
 }
});
test('week labels distinguish month and year crossings',()=>{
 for(const [input,expected] of [
  ['2026-11-22','16–22 November'],
  ['2026-11-30','30 November – 6 December'],
  ['2027-01-01','28 December 2026 – 3 January 2027'],
 ]){const {start,end}=calendarWeekRange(new Date(input+'T12:00:00'));assert.equal(calendarWeekTitle(start,end),expected);}
});
