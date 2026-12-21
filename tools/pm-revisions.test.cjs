'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const {session,exported}=require('./pm-session.cjs');
function capture(a,note=''){
 a.revisionPrompt();a.fields({revNote:note});a.saveRevision();
 return a.state.job.revisions.at(-1)
}
function north(a){a.bidBoard();a.bidPreview(2);a.bidApply()}
function target(a,n){a.profitDialog();a.profitSet(n);a.profitApply()}
test('20 percent gross margin uses rounded full cents, not 20 percent markup',()=>{
 const a=session();a.profitDialog();a.fields({target:'20,00'});a.profitLive();
 assert.equal(a.amount().total,1397.83);
 assert.match(a.get('profitResult').innerHTML,/1\.519,38/);a.profitApply();
 assert.equal(a.amount().total,1519.38);assert.equal(a.amount().markup,303.88);
 assert.equal(a.grossMargin(a.amount()),20);
 const restored=session(a.storage);assert.equal(restored.amount().total,1519.38);
 restored.editExtras();restored.acceptForm();assert.equal(restored.amount().total,1519.38);
});
test('Margin calculator gives the minimum cent for each reachable percent at several costs',()=>{
 const a=session();const j=a.state.job;
 for(const labor of [0,0.01,71.19,450,7501.9,100000,999998914]){
  const job={...j,laborCost:labor},c=BigInt(Math.round(a.P.calc(job).baseCost*100));
  for(let bp=0;bp<=8333;bp+=31){
   const quote=a.targetPrice(job,String(bp/100));
   const t=BigInt(Math.round(quote.total*100)),q=BigInt(10000-bp);
   assert.ok(t*q>=10000n*c);assert.ok((t-1n)*q<10000n*c);
  }
 }
});
test('Reject invalid targets, missing price or zero base without changing saved rates',()=>{
 const a=session(),j=a.state.job;a.profitDialog();
 for(const value of ['','-2','9.005','83.34','125','1e2','6,000','two']){
  a.fields({target:value});a.profitLive();assert.equal(a.get('profitOK').disabled,true);a.profitApply();assert.equal(j.markupPercent,15)
 }
 assert.equal(a.targetPrice(j,',5').margin,.5);assert.equal(a.targetPrice(j,0).total,1215.50);
 assert.throws(()=>a.targetPrice({...j,bulkPerM3:0},'25'));
 assert.throws(()=>a.targetPrice({...j,bulkPerM3:.00001,deliveryCost:0,laborCost:0,bars:0,panels:0},'20'));
});
test('A frozen first quote and the second quote do not drift when the working copy changes',()=>{
 const a=session(),old=capture(a,'Private memo');
 north(a);assert.equal(a.amount().total,1343.2);target(a,20);const current=capture(a);
 assert.deepEqual([old.no,old.cost,old.total,current.no,current.cost,current.total],[1,1215.50,1397.83,2,1168,1460]);
 assert.equal(old.job.bids,undefined);assert.equal(current.job.revisions,undefined);
 const b=session(a.storage);assert.equal(b.state.book.length,1);assert.equal(b.state.job.revisions.length,2);
 b.revisionList();b.revisionDetail(1);assert.match(b.modal.innerHTML,/62,17/);assert.match(b.modal.innerHTML,/Private memo/);
 b.restoreRevision(1);assert.equal(b.amount().total,1460);b.restoreRevision(1,true);assert.equal(b.amount().total,1397.83);
 assert.equal(b.state.job.bids.length,3);assert.equal(b.state.job.revisions.length,2);assert.ok(b.state.dirty);
 assert.equal(b.state.book[0].job.bulkPerM3,current.job.bulkPerM3);
});
test('Identical draft cannot create duplicate version, equal-price scope or client changes remain visible',()=>{
 const a=session(),v=capture(a);
 assert.throws(()=>a.captureRevision(a.state.job));a.state.job.bids[0].name='Renamed';assert.throws(()=>a.captureRevision(a.state.job));
 a.state.job.lines[0].name='Outside';a.state.job.client='New client';assert.equal(a.amount().total,v.total);
 assert.equal(a.comparisonNotes(v,a.state.job).length,2);
 const v2=capture(a);assert.equal(v2.no,2);assert.equal(v.job.client,'Morgan Ellis');
 assert.equal(v2.job.lines[0].name,'Outside')
});
test('Reject unpriced, empty and excessive archives',()=>{
 const a=session();assert.throws(()=>a.captureRevision({...a.state.job,title:' '}));
 assert.throws(()=>a.captureRevision({...a.state.job,bulkPerM3:0}));
 for(let i=0;i<20;i++){a.state.job.laborCost+=1;const v=capture(a);assert.equal(v.no,i+1)}
 assert.throws(()=>a.captureRevision(a.state.job));const b=session(a.storage);assert.equal(b.state.job.revisions.length,20);
 b.replaceJob('duplicate',0,true);assert.equal(b.revisionsOf(b.state.job).length,0);
 b.replaceJob('rates',0,true);assert.equal(b.revisionsOf(b.state.job).length,0);
});
test('Reference export includes the old recipient, date, revision and amount only',async()=>{
 const a=session(),v=capture(a,'HIDDEN NOTE');north(a);target(a,20);a.state.job.client='New recipient';
 a.reviewPDF(false,1);assert.match(a.modal.innerHTML,/Morgan Ellis/);assert.doesNotMatch(a.modal.innerHTML,/New recipient|HIDDEN NOTE|13,04|Central/);
 a.downloadPDF(false,1);const pdf=await exported(a.downloads[0]);assert.match(a.downloads[0].filename,/R01.pdf$/);
 assert.match(pdf,/Revision 1/);assert.match(pdf,/1,397\.83/);assert.match(pdf,/Morgan Ellis/);
 const date=new Date(v.issuedDay).toLocaleDateString('en-US',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'});
 assert.ok(pdf.includes(date));assert.doesNotMatch(pdf,/Central|North|1,215\.50|13\.04|HIDDEN NOTE|New recipient|1,460\.00/);
 a.downloadPDF(true,1);assert.equal(a.downloads.length,1)
});
test('Current client quote automatically carries an exact matching revision, changed price does not',async()=>{
 const a=session();capture(a);a.downloadPDF(false);assert.match(await exported(a.downloads[0]),/Revision 1/);
 a.state.job.markupPercent=17;a.downloadPDF(false);assert.doesNotMatch(await exported(a.downloads[1]),/Revision 1/);
 a.downloadPDF(true);const pdf=await exported(a.downloads[2]);assert.match(pdf,/Central/);assert.match(pdf,/14\.53%/);assert.equal(a.grossMargin(a.amount()),14.53);
 // This example has no half-cent rounding in the contribution.
 a.state.job.laborCost=450.5;assert.equal(a.amount().baseCost,1216);
 a.downloadPDF(true);assert.match(await exported(a.downloads[3]),/14\.52%/);assert.equal(a.grossMargin(a.amount()),14.52)
});
test('North plus target margin yields separate safe client and private PDFs',async()=>{
 const a=session();capture(a);north(a);target(a,20);capture(a,'Private note');a.downloadPDF(false);a.downloadPDF(true);
 const client=await exported(a.downloads[0]),cost=await exported(a.downloads[1]);
 assert.match(client,/Revision 2/);assert.match(client,/1,460\.00/);
 assert.doesNotMatch(client,/North|292\.00|1,168\.00|20\.00%|Private note/);
 for(const term of ['North','1,168.00','292.00','20.00%'])assert.ok(cost.includes(term),term);
});
test('Portable private backup restores a separate copy including revision history and offers',async()=>{
 const a=session();capture(a);north(a);target(a,20);capture(a);
 a.backupAsk();a.backupDownload();const f=a.downloads[0];assert.match(f.filename,/PRIVATE/);
 const saved=await f.blob.text(),b=session();b.saveJob();b.shelf();
 const field=b.get('backupIn');field.files=[f.blob];await b.importBackup(field);
 assert.match(b.modal.innerHTML,/Kopya aç/);assert.equal(b.amount().total,1397.83);
 b.confirmImport();assert.equal(b.state.id,null);assert.equal(b.state.job.revisions.length,2);assert.equal(b.amount().total,1460);
 assert.equal(b.state.book.length,1);b.saveJob();assert.equal(b.state.book.length,2);
 const old=JSON.parse(saved);old.job.revisions[0].cost++;assert.throws(()=>b.readBackupText(JSON.stringify(old)));
});
test('Persisted logo is pooled once for many revisions, malformed archives cannot overwrite state',()=>{
 const a=session(),job=a.state.job;job.logo='data:image/jpeg;base64,YWFhYQ==';
 capture(a);north(a);capture(a);const s=a.backupText(a.state.job);assert.equal(s.split(job.logo).length,2);
 const b=session(a.storage);assert.equal(b.state.job.revisions[0].job.logo,job.logo);
 const broken=a.unpackLocal(s);broken.job.revisions[0].job.bids=[];assert.throws(()=>a.readBackupText(JSON.stringify(broken)));
 delete broken.job.revisions[0].job.bids;broken.job.bids[0].bulkPerM3=-3;assert.throws(()=>a.readBackupText(JSON.stringify(broken)));
 assert.throws(()=>a.readBackupText('{"kind":"other"}'))
});
test('A quota failure leaves a complete backup available for the session',()=>{
 const a=session({},true);capture(a);assert.match(a.get('banner').textContent,/yedek/);const backup=a.backupText(a.state.job);
 assert.equal(a.readBackupText(backup).revisions[0].total,1397.83);
});
test('Version notes and titles are literal text in dialogs',()=>{
 const a=session();a.state.job.title='<em>estimate</em>';capture(a,'<a href=x>note</a>');
 a.revisionList();assert.doesNotMatch(a.modal.innerHTML,/<a href=x>/);
 a.revisionDetail(1);assert.match(a.modal.innerHTML,/&lt;em&gt;/);assert.doesNotMatch(a.modal.innerHTML,/<em>|<a href=x>/)
});
test('Two-revision walkthrough protects an unsaved draft and isolates the example from saved jobs',()=>{
 const a=session();a.saveJob();a.setSupply('bag');a.shelf();
 assert.match(a.modal.innerHTML,/İki sürümlü örneği dene/);
 a.exampleHistory();assert.match(a.modal.innerHTML,/Kaydedilmemiş/);
 assert.equal(a.amount().total,1766.4);a.exampleHistory(true);
 assert.equal(a.amount().total,1460);assert.equal(a.state.id,null);
 assert.match(a.modal.innerHTML,/62,17/);assert.match(a.modal.innerHTML,/109,67/);assert.match(a.modal.innerHTML,/47,50/);
 assert.equal(a.state.book.length,1);assert.equal(a.revisionsOf(a.state.book[0].job).length,0);
});
test('Older web data without supplier or revision keys is still usable',()=>{
 const a=session(),j=a.P.sample();delete j.bids;delete j.revisions;
 const b=session({'pourmark.web.2':JSON.stringify({job:j,book:[],id:null,focus:0,dirty:false,sample:false})});
 assert.equal(b.amount().total,1397.83);assert.equal(b.get('banner').textContent,'');
 capture(b);assert.equal(b.state.job.revisions[0].no,1);assert.equal(session(b.storage).state.job.revisions.length,1)
});
