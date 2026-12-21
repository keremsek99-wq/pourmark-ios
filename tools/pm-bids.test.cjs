'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'), path=require('node:path');
const htmlPath=path.resolve(__dirname,'../preview/PourMark.html');
const source=[...fs.readFileSync(htmlPath,'utf8').matchAll(/<script\b[^>]*>([\s\S]*?)<\/script\s*>/gi)].at(-1)[1];
test('The preview includes the tested estimating engine',()=>{
 const engine=fs.readFileSync(path.resolve(__dirname,'pm-engine.js'),'utf8');
 assert.ok(source.trim().replace(/\r\n/g,'\n').startsWith(engine.trim().replace(/\r\n/g,'\n')));
});
const boot=new Function('document','window','localStorage','setTimeout','clearTimeout',source+
  '\nreturn {P,get j(){return state.job},draw,bidBoard,bidRanking,bidPreview,bidApply,bidEdit,bidLive,bidSave,bidDelete,bidConfirmDelete,validBidList,setUnits,setSupply,saveJob};');
function launch(memory={}){
 const nodes={};
 const get=id=>nodes[id]??={
  value:'',textContent:'',open:false,showModal(){this.open=true},close(){this.open=false},
  scrollIntoView(){},parentElement:{classList:{toggle(){}}},
  get innerHTML(){return this.html||''},
  set innerHTML(s){
   this.html=s;
   if(id==='modal'){
    get('errbox').textContent='';
    for(const [,field,v] of s.matchAll(/<input[^>]*\bid="(f_bid_\w+)"[^>]*\bvalue="([^"]*)"/g))
     get(field).value=v.replaceAll('&quot;','"').replaceAll('&#39;',"'").replaceAll('&lt;','<').replaceAll('&gt;','>').replaceAll('&amp;','&')
   }
  }
 };
 const storage={getItem:k=>memory[k]??null,setItem(k,v){memory[k]=v}};
 const a=boot({getElementById:get},{innerWidth:390,scrollTo(){}},storage,()=>0,()=>{});
 return Object.assign(a,{get,memory,modal:()=>get('modal').innerHTML,error:()=>get('errbox').textContent,
  set(values){for(const [k,v] of Object.entries(values)){assert.ok(nodes['f_bid_'+k]);get('f_bid_'+k).value=String(v)}},
  total:()=>a.P.calc(a.j).total})
}
test('Supplier panel ranks delivered cost including minimums, previews before changes and persists after save',()=>{
 const a=launch();assert.match(a.get('root').innerHTML,/bidBoard\(\)/);
 const rows=a.bidRanking(a.j).ranked;
 assert.deepEqual(rows.map(x=>[x.b.name,x.r.truckCost,x.r.total]),[['North',610,1343.2],['Central',657.5,1397.83],['River',700,1446.7]]);
 a.bidBoard();assert.match(a.modal(),/47,50/);assert.match(a.modal(),/bidPreview\(2\)/);
 a.bidPreview(2);assert.equal(a.total(),1397.83);assert.match(a.modal(),/54,63/);
 a.bidBoard();assert.equal(a.total(),1397.83);a.bidPreview(2);a.bidApply();
 assert.equal(a.total(),1343.2);a.saveJob();
 const b=launch(a.memory);assert.deepEqual(b.j.bids,a.j.bids);assert.equal(b.total(),1343.2)
});
test('New supplier accepts decimal comma and prevents invalid, duplicate, ambiguous and over-limit bids',()=>{
 const a=launch();a.bidBoard();a.bidEdit(-1);a.set({name:' cENTRAl ',rate:'120,25'});a.bidSave();
 assert.match(a.error(),/zaten/);a.set({name:'Grey',rate:'1,250'});a.bidSave();assert.ok(a.error());
 a.set({rate:'0'});a.bidSave();assert.ok(a.error());assert.equal(a.j.bids.length,3);
 a.set({rate:'120,25',min:4,step:'0,5',delivery:23});a.bidLive();
 assert.match(a.get('bidTotals').innerHTML,/504,00/);a.bidSave();assert.equal(a.j.bids.length,4);
 assert.equal(a.bidRanking(a.j).ranked[0].r.truckCost,504);assert.equal(a.total(),1397.83);
 for(let i=4;i<10;i++){a.bidEdit(-2);a.set({name:'Firma '+i});a.bidSave()}
 assert.equal(a.j.bids.length,10);a.bidEdit(-1);assert.match(a.error(),/10/);
});
test('Untouched bid fields retain precision across unit changes, removal preserves applied terms',()=>{
 const a=launch(),orig=JSON.stringify(a.j.bids);
 for(const units of ['metric','us','metric','us']){
  a.setUnits(units);a.bidBoard();
  for(let i=0;i<3;i++){a.bidEdit(i);a.bidSave()}
  assert.equal(JSON.stringify(a.j.bids),orig)
 }
 a.bidDelete(0);assert.equal(a.j.bids.length,3);a.bidBoard();a.bidDelete(0);a.bidConfirmDelete();
 assert.equal(a.j.bids.length,2);assert.equal(a.total(),1397.83);
});
test('Supplier previews reject changed scopes, prices and deleted selection',()=>{
 const a=launch();a.bidBoard();a.bidPreview(2);a.j.laborCost+=10;a.bidApply();
 assert.match(a.error(),/değişti/);assert.equal(a.j.deliveryCost,95);
 a.bidBoard();a.bidEdit(1);a.j.bids[1].deliveryCost=5;a.bidSave();assert.match(a.error(),/değişti/);assert.equal(a.j.bids[1].deliveryCost,5);
 a.bidBoard();a.bidDelete(1);a.j.bids.shift();a.bidConfirmDelete();assert.match(a.error(),/değişti/);assert.equal(a.j.bids.length,2);
});
test('Bagged and unpriced baselines compare correctly without synthetic savings',()=>{
 const a=launch();a.setSupply('bag');a.bidBoard();a.bidPreview(2);assert.match(a.modal(),/368,00/);
 a.j.bagCost=0;a.bidBoard();a.bidPreview(2);assert.doesNotMatch(a.modal(),/Eski müşteri teklifi|Teklif farkı/);
 a.bidApply();assert.equal(a.j.supply,'truck');assert.equal(a.total(),1343.2);
});
test('Unsafe names are escaped, corrupt offers rejected and oversized quotes isolated',()=>{
 const a=launch();assert.equal(a.validBidList(undefined),true);assert.equal(a.validBidList(null),false);
 assert.equal(a.validBidList([...a.j.bids,a.j.bids[0]]),false);
 assert.equal(a.validBidList([{...a.j.bids[0],bulkPerM3:0}]),false);
 a.bidBoard();a.bidEdit(-2);a.set({name:'<img src="x">'});a.bidSave();assert.doesNotMatch(a.modal(),/<img src="x">/);
 assert.match(a.modal(),/&lt;img src=&quot;x&quot;&gt;/);
 a.j.bids[0].bulkPerM3=1e9;a.bidBoard();assert.match(a.modal(),/Sıralama dışı/);
 assert.equal(a.bidRanking(a.j).excluded.length,1);
});
