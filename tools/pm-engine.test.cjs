'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'), path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'pm-engine.js'),'utf8');
const {sample,blank,line,net,order,calc,units,parse,cents}=new Function(source+'\n;return pourEngine()')();
const us=units('us');
const yd=us.cubicMetresPerBulk, ft3=us.cubicMetresPerBagUnit;
const near=(a,b,tol=1e-10)=>assert(Math.abs(a-b)<tol,a+' vs '+b);
const invalid=(fn,code,index)=>assert.throws(fn,err=>err.code===code && err.message===code &&
  (index===undefined || err.index===index));
const slab=(v,waste=0)=>({...line(),first:1,second:1,depth:v,wastePercent:waste});
const quote=changes=>calc({...blank(),lines:[slab(1)],...changes});

test('Cedar House, combined geometry and one rounded truck delivery',()=>{
  const job=sample(), e=calc(job);
  assert.equal(job.title,'Cedar House');
  assert.equal(job.lines.length,3);
  near(net(job.lines[0])/ft3,72);
  near(net(job.lines[1])/ft3,12);
  near(net(job.lines[2])/ft3,1.5*Math.PI);
  near(e.net/ft3,84+1.5*Math.PI);
  near(e.order/yd,(84+1.5*Math.PI)*1.1/27);
  near(e.truckM3/yd,3.75);
  assert.deepEqual([e.bags,e.concrete,e.delivery,e.rebar,e.forms,e.materials,e.labor,e.baseCost,
    e.markup,e.total,e.truckCost,e.bagsCost,e.priced],[163,562.5,95,52,56,670.5,450,1215.5,
    182.33,1397.83,657.5,978,true]);
});
test('Changing to bags removes delivery without affecting comparison quotes',()=>{
  const j=sample(), truck=calc(j);
  j.supply='bag';
  const e=calc(j);
  for(const key of ['net','order','bags','truckM3','truckCost','bagsCost']) assert.equal(e[key],truck[key]);
  assert.deepEqual([e.concrete,e.delivery,e.materials,e.baseCost,e.markup,e.total,e.priced],
    [978,0,1086,1536,230.4,1766.4,true]);
  assert.equal(cents(e.bagsCost-e.truckCost),320.5);
});
test('Blank and shape factories produce independent editable jobs',()=>{
  const a=blank(), b=blank(), j=sample();
  invalid(()=>calc(a),'dimensions',0);
  a.lines[0].first=15;
  assert.equal(b.lines[0].first,null);
  j.lines[0].first=15;
  assert.notEqual(sample().lines[0].first,15);
  for(const shape of ['slab','footing','curb','stairs','column']){
    const d=line(shape);
    assert.equal(d.shape,shape);
    assert(net(d)>0 && order(d)>=net(d));
  }
});
test('Unit display switch and serialization leave costs and SI quantities unchanged',()=>{
  const j=sample(), e=calc(j);
  j.units='metric';
  assert.deepEqual(calc(j),e);
  assert.deepEqual(calc(JSON.parse(JSON.stringify(j))),e);
  const m=units('metric');
  assert.equal(m.long,'m');assert.equal(m.short,'cm');
  assert.equal(m.cubicMetresPerBulk,1);assert.equal(m.cubicMetresPerBagUnit,0.001);
  near(yd/ft3,27);near(us.metresPerLong/us.metresPerShort,12);
  near(j.bulkPerM3*yd,150);
});
test('Legacy 18 by 12 ft patio stays at 132 bags despite floating-point conversion',()=>{
  const j={...blank(),lines:[line()],laborCost:300,bulkPerM3:150/yd,bagCost:6,markupPercent:15};
  const e=calc(j);
  near(e.net/yd,72/27);near(e.order/yd,79.2/27);near(e.truckM3,e.order);
  assert.deepEqual([e.bags,e.concrete,e.markup,e.total],[132,440,111,851]);
  j.supply='bag';
  assert.equal(calc(j).total,1255.8);
  j.lines[0].wastePercent=10.01;
  assert.equal(calc(j).bags,133);
});
test('Slabs, footings and curbs use rectangular volumes and identical piece counts',()=>{
  for(const shape of ['slab','footing','curb']){
    const d={...line(shape),first:10,second:0.2,depth:0.3,count:4,wastePercent:5};
    near(net(d),2.4);near(order(d),2.52);
  }
});
test('Columns use diameter and ignore depth, solid stairs sum step heights',()=>{
  const d={...line('column'),first:3,second:0.6,count:2,depth:null};
  near(net(d),0.54*Math.PI);
  const stairs={...line('stairs'),first:1.2,second:0.3,depth:0.18,steps:4,count:2};
  near(net(stairs),1.296);
  near(net({...stairs,steps:1}),0.1296);
  near(net({...stairs,steps:100}),654.48);
});
test('Independent allowances are applied before summing all sections',()=>{
  const e=quote({lines:[slab(1,100),slab(3,0),slab(2,5)]});
  near(e.net,6);
  near(e.order,7.1);
  near(e.truckM3,7.1);
});
test('One bag or truck increment may serve several small sections',()=>{
  const e=quote({lines:[slab(0.03),slab(0.04),slab(0.03)],yieldM3:0.1,incrementM3:0.25,
    deliveryCost:75,bulkPerM3:100,bagCost:7});
  assert.equal(e.bags,1);near(e.truckM3,0.25);
  assert.equal(e.truckCost,100);assert.equal(e.bagsCost,7);
});
test('Minimum applies only to truck before upward rounding to increment',()=>{
  const base={minimumM3:2.51,incrementM3:0.25,yieldM3:0.01};
  const e=quote(base);
  near(e.truckM3,2.75);assert.equal(e.bags,100);
  near(quote({...base,incrementM3:0}).truckM3,2.51);
  near(quote({...base,lines:[slab(3.1)]}).truckM3,3.25);
  near(quote({...base,minimumM3:0,incrementM3:0}).truckM3,1);
});
test('Tolerance suppresses conversion noise while preserving real overages',()=>{
  const rates={yieldM3:0.1,incrementM3:0.1};
  const almost=quote({...rates,lines:[slab(0.1),slab(0.2)]});
  assert.equal(almost.bags,3);
  near(almost.truckM3,0.3);
  const extra=quote({...rates,lines:[slab(0.300000001)]});
  assert.equal(extra.bags,4);near(extra.truckM3,0.4);
});
test('Half-cent line rounding, including separate delivery and markup',()=>{
  assert.equal(cents(1.005),1.01);assert.equal(cents(2.675),2.68);
  assert.equal(cents(2.67499),2.67);
  const e=quote({bulkPerM3:1.005,deliveryCost:1.005,laborCost:0.005,
    bars:3,barCost:0.005,panels:1,panelCost:0.005,markupPercent:25});
  assert.deepEqual([e.concrete,e.delivery,e.truckCost,e.rebar,e.forms,e.labor,e.materials,e.baseCost,e.markup,e.total],
    [1.01,1.01,2.02,0.02,0.01,0.01,1.04,2.06,0.52,2.58]);
});
test('Zero selected price means quantities only, even with priced labor or delivery',()=>{
  const j={...sample(),bulkPerM3:0};
  assert.equal(calc(j).priced,false);
  j.supply='bag';assert.equal(calc(j).priced,true);
  j.bagCost=0;assert.equal(calc(j).priced,false);
  j.bulkPerM3=200;assert.equal(calc(j).priced,false);
  j.supply='truck';assert.equal(calc(j).priced,true);
});
test('Parser understands safe decimal and grouped forms and rejects ambiguous entries',()=>{
  for(const [s,n] of [['1200',1200],['1,200.50',1200.5],['1.200,50',1200.5],['12,345,678',12345678],
    ['0,125',0.125],[' 2,75 ',2.75],['.5',0.5],[',5',0.5],['1.200',1.2],['3.',3],['1000000000',1e9]])
    assert.equal(parse(s),n,s);
  for(const s of ['1,200','95,000','1,20,000.00','1,2.5','-2','1e-9','1 200','',' ','1..2','NaN',
    'Infinity','.',',','1000000001',null,undefined]) assert.equal(parse(s),null,String(s));
});
test('Error index identifies the failing line, including zero and missing dimensions',()=>{
  const j=sample();
  j.lines[1].second=null;
  invalid(()=>calc(j),'dimensions',1);
  for(const bad of [0,-1,null,NaN,Infinity,undefined,'1']){
    invalid(()=>net({...line(),first:bad}),'dimensions');
    invalid(()=>net({...line(),second:bad}),'dimensions');
    invalid(()=>net({...line(),depth:bad}),'dimensions');
  }
  invalid(()=>net({...line(),shape:'invalid'}),'dimensions');
  invalid(()=>line('invalid'),'dimensions');
});
test('Piece count, step count and allowance limits',()=>{
  for(const bad of [0,-1,1.5,null,NaN,Infinity,1000]) invalid(()=>net({...line(),count:bad}),'count');
  for(const bad of [0,-1,1.5,null,NaN,Infinity,101]) invalid(()=>net({...line('stairs'),steps:bad}),'steps');
  for(const bad of [-1,null,NaN,Infinity,100.01]) invalid(()=>order({...line(),wastePercent:bad}),'waste');
  near(net({...slab(1),count:999}),999);
});
test('One to fifty sections allowed. Accumulation does not add a spurious bag',()=>{
  invalid(()=>quote({lines:[]}),'lines');
  invalid(()=>quote({lines:Array(51).fill(slab(1))}),'lines');
  const e=quote({lines:Array(50).fill(slab(0.1)),yieldM3:0.1,incrementM3:0.1});
  assert.equal(e.bags,50);
  near(e.order,5);near(e.truckM3,5);
});
test('Reject missing or non-finite rates, charges, procurement settings and quantities',()=>{
  const fields={bulkPerM3:'price',bagCost:'price',laborCost:'price',markupPercent:'price',
    deliveryCost:'delivery',minimumM3:'minimum',incrementM3:'increment',yieldM3:'yield',
    bars:'extras',barCost:'extras',panels:'extras',panelCost:'extras'};
  for (const [k,code] of Object.entries(fields))
    for(const bad of [-1,NaN,Infinity,null,undefined,'1']) invalid(()=>quote({[k]:bad}),code);
  for(const bad of [1.5,1e6+1]) invalid(()=>quote({bars:bad}),'extras');
  invalid(()=>quote({panels:0.1}),'extras');
  invalid(()=>quote({yieldM3:0}),'yield');
  invalid(()=>quote({markupPercent:501}),'price');
  invalid(()=>quote({supply:'mix'}),'supply');
  invalid(()=>quote({units:'unknown'}),'units');
});
test('Bound unsupported scale and cost for both supply methods',()=>{
  invalid(()=>quote({lines:[slab(1e-7)]}),'scale',0);
  invalid(()=>quote({lines:[slab(500001),slab(500001)]}),'scale');
  invalid(()=>quote({lines:[slab(900000)],incrementM3:600000}),'scale');
  invalid(()=>quote({yieldM3:1e-10}),'scale');
  invalid(()=>quote({incrementM3:1e-10}),'scale');
  invalid(()=>quote({bagCost:1e9}),'scale');
  invalid(()=>quote({bulkPerM3:1e9,deliveryCost:1,supply:'bag'}),'scale');
  assert.equal(quote({yieldM3:1,lines:[slab(1e6)]}).bags,1e6);
  assert.equal(quote({yieldM3:1e-9}).bags,1e9);
});
test('Repeatable mixed geometry runs preserve volume, money and inputs',()=>{
  let seed=42;
  const rand=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
  const shapes=['slab','footing','column','curb','stairs'];
  for(let i=0;i<120;i++){
    const j=sample();
    j.lines=Array.from({length:1+Math.floor(rand()*12)},()=>({
      ...line(shapes[Math.floor(rand()*5)]),wastePercent:rand()*30,count:1+Math.floor(rand()*7)
    }));
    j.supply=i%2 ? 'truck' : 'bag';
    j.minimumM3=rand()*4;
    j.incrementM3=rand()*0.5+0.01;
    j.markupPercent=rand()*50;
    const before=JSON.stringify(j);
    const e=calc(j);
    assert.equal(JSON.stringify(j),before);
    assert(e.net<=e.order);
    assert(e.truckM3+1e-10>=Math.max(e.order,j.minimumM3));
    assert(e.truckM3<Math.max(e.order,j.minimumM3)+j.incrementM3+1e-10);
    assert(e.bags*j.yieldM3+1e-10>=e.order && (e.bags-1)*j.yieldM3<e.order);
    assert.equal(cents(e.concrete+e.delivery),j.supply==='truck'?e.truckCost:e.bagsCost);
    assert.equal(cents(e.materials+e.labor+e.delivery),e.baseCost);
    assert.equal(cents(e.baseCost+e.markup),e.total);
  }
});
