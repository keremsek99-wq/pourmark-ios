'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const {session,exported}=require('./pm-session.cjs');
test('Sample dashboard, mobile section selection, and unchanged mixed-unit forms',()=>{
  const a=session(), initial=a.amount();
  assert.equal(initial.total,1397.83);assert.match(a.html(),/Cedar House/);
  a.selectRow(1);a.scrollCosts();a.explain();a.dismiss();
  assert.match(a.html(),/Merdiven/);
  for(const u of ['metric','us','metric']){
    a.setUnits(u);
    for(const idx of [0,1,2]){a.editLine(idx);a.acceptForm();assert(!a.modal.open)}
    a.editPrices();a.acceptForm();assert(!a.modal.open);
    assert.deepEqual(a.amount(),initial);
  }
  assert.equal(session(a.storage).state.job.units,'metric');
});
test('Supply change, safe decimal input and rate conversion to cubic metres',()=>{
  const a=session();a.setSupply('bag');assert.equal(a.amount().total,1766.4);
  a.editPrices();a.fields({bagCost:'4,50',bulkPerM3:'180',deliveryCost:'20'});a.refreshForm();
  assert.equal(a.amount().bagsCost,978);
  a.acceptForm();assert.equal(a.amount().bagsCost,733.5);assert.equal(a.amount().truckCost,695);
  a.setUnits('metric');a.editPrices();a.fields({bulkPerM3:'200',yieldM3:'20',minimumM3:'4',incrementM3:'0,5'});
  a.acceptForm();a.setSupply('truck');
  assert.equal(a.amount().truckCost,820);assert.equal(a.state.job.yieldM3,0.02);
  assert.equal(a.amount().bags,139);
});
test('Invalid rates, extras and section dimensions leave prior values intact',()=>{
  const a=session(), base=a.amount();
  for(const [edit,fields] of [[()=>a.editPrices(),{bulkPerM3:'1,200'}],[()=>a.editPrices(),{yieldM3:'0'}],
      [()=>a.editExtras(),{bars:1.5}],[()=>a.editExtras(),{markupPercent:501}],
      [()=>a.editLine(1),{steps:0}],[()=>a.editLine(0),{wastePercent:101}],[()=>a.editLine(0),{depth:''}]]){
    edit();a.fields(fields);a.refreshForm();a.acceptForm();
    assert(a.modal.open);assert(a.get('errbox').textContent);assert.deepEqual(a.amount(),base);a.dismiss();
  }
  a.editExtras();a.fields({markupPercent:0,laborCost:'125,75'});a.acceptForm();
  assert.equal(a.amount().total,891.25);
});
test('Copy a section independently, require removal confirmation and keep the final section',()=>{
  const a=session(), j=a.state.job;
  a.lineActions(1);a.cloneLine(1);assert.equal(j.lines.length,4);assert.equal(a.state.focus,2);
  a.editLine(2);a.fields({name:'New flight',steps:5});a.acceptForm();
  assert.equal(a.state.job.lines[1].steps,3);
  a.removeLine(2);assert(a.modal.open);assert.equal(a.state.job.lines.length,4);
  a.removeLine(2,true);assert.equal(a.amount().total,1397.83);
  for(const i of [2,1,0])a.removeLine(i,true);
  assert.equal(a.state.job.lines.length,1);assert.equal(a.state.focus,0);
});
test('New job, blank name, metric first section and additional circular and rectangular shapes',()=>{
  const a=session();a.replaceJob('new');a.fields({title:'  '});a.applyJob('start');
  assert(a.modal.open);assert(a.get('errbox').textContent);
  a.pickProjectUnit('metric');a.fields({title:'  Avlu  ',client:'Öz & İş',contractor:'Deneme'});a.applyJob('start');
  assert.equal(a.state.job.units,'metric');assert(a.modal.open);
  a.fields({first:4,second:3,depth:10,wastePercent:0});a.acceptForm();
  assert.equal(a.state.job.lines.length,1);assert.equal(a.amount().priced,false);
  for(const shape of ['column','footing','curb']){
    a.editLine(-1);a.chooseShape(shape);a.fields({first:2,second:20,wastePercent:0,...(shape==='column'?{}:{depth:10})});
    a.acceptForm();assert(!a.modal.open);
  }
  assert.equal(a.state.job.title,'Avlu');assert.equal(a.state.job.lines.length,4);
  assert(Math.abs(a.amount().net-(1.2+Math.PI*0.02+0.08))<1e-10);
  assert.match(a.html(),/Öz &amp; İş/);
});
test('Store, overwrite, reload and duplicate jobs independently, then remove a record',()=>{
  const a=session();a.saveJob();const id=a.state.id;
  a.setSupply('bag');assert.equal(a.state.book[0].job.supply,'truck');a.saveJob();
  assert.equal(a.state.id,id);assert.equal(a.state.book.length,1);
  const b=session(a.storage);assert.deepEqual(b.state,a.state);b.shelf();b.shelfActions(0);b.replaceJob('duplicate',0);
  assert.equal(b.state.id,null);assert(b.state.dirty);b.setSupply('truck');b.saveJob();
  assert.notEqual(b.state.id,id);assert.equal(b.state.book.length,2);
  assert.equal(b.state.book[1].job.supply,'bag');
  b.eraseRecord(0);assert.equal(b.state.book.length,2);b.eraseRecord(0,true);
  assert.equal(b.state.book.length,1);assert.equal(b.state.id,null);assert(b.state.dirty);
  b.replaceJob('open',0);assert.equal(b.state.job.supply,'truck');assert(b.modal.open);
  b.replaceJob('open',0,true);assert.equal(b.state.id,id);assert.equal(b.amount().total,1766.4);
});
test('Reuse supplier settings without inheriting the client, quantities or labor',()=>{
  const a=session();a.setUnits('metric');a.setSupply('bag');a.saveJob();
  const prev=a.state.book[0].job;a.replaceJob('rates',0);
  for(const k of ['contractor','units','supply','deliveryCost','minimumM3','incrementM3','bulkPerM3','bagCost',
    'yieldM3','barCost','panelCost','markupPercent'])assert.equal(a.state.job[k],prev[k]);
  for(const k of ['client','title','bars','panels','laborCost'])assert.equal(a.state.job[k],a.P.blank()[k]);
  assert.equal(a.state.job.lines[0].first,null);assert.equal(a.state.id,null);
  const b=session(a.storage);
  assert.equal(b.state.job.client,'');assert.equal(b.state.job.units,'metric');assert.equal(b.state.book.length,1);
});
test('Client preview and PDF hide internal amounts while the internal export includes them',async()=>{
  const a=session();a.reviewPDF(false);
  assert.match(a.modal.innerHTML,/\$1,397\.83/);
  assert.doesNotMatch(a.modal.innerHTML,/1[,.]215[,.]50|182[,.]33|markup|Toplam maliyet|Nakliye/i);
  a.downloadPDF(false);assert.match(a.downloads[0].filename,/Estimate-Cedar-House\.pdf$/);
  const quote=await exported(a.downloads[0]);
  assert.match(quote,/Cedar House/);assert.match(quote,/1,397\.83/);
  assert.doesNotMatch(quote,/markup|cost sheet|1,215\.50|182\.33|657\.50|978\.00|450\.00|562\.50/i);
  a.reviewPDF(true);assert.match(a.modal.innerHTML,/Toplam maliyet/);
  a.downloadPDF(true);assert.match(a.downloads[1].filename,/INTERNAL/);
  const cost=await exported(a.downloads[1]);assert.match(cost,/INTERNAL/);assert.match(cost,/1,215\.50/);assert.match(cost,/182\.33/);
});
test('A missing selected rate produces a true quantity-only PDF, even with labor',async()=>{
  const a=session();a.editPrices();a.fields({bulkPerM3:0});a.acceptForm();
  assert.equal(a.amount().priced,false);a.reviewPDF(false);
  assert.match(a.modal.innerHTML,/Quantities only/);assert.doesNotMatch(a.modal.innerHTML,/Total · USD/);
  a.downloadPDF(false);assert.match(a.downloads[0].filename,/Quantities/);
  const quote=await exported(a.downloads[0]);assert.match(quote,/QUANTITIES ONLY/);assert.doesNotMatch(quote,/\$[0-9]|markup|Estimated total/i);
});
test('Persistence failure and corrupt prior data are visible and do not overwrite storage',()=>{
  const s={'pourmark.web.2':'{'}, a=session(s);
  a.saveJob();assert.equal(s['pourmark.web.2'],'{');assert(a.get('banner').textContent);
  const b=session({},true);b.saveJob();assert(b.get('banner').textContent);
  assert.equal(b.state.book.length,1);assert.deepEqual(b.storage,{});
});
