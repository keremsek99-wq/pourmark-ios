'use strict';
// All internal lengths are metres, volumes cubic metres, prices USD.
// Changing display units leaves dimensions and prices untouched.
function pourEngine() {
  const us = Object.freeze({long:'ft', short:'in', bulk:'yd³', bag:'ft³',
    metresPerLong:0.3048, metresPerShort:0.0254,
    cubicMetresPerBulk:0.764554857984, cubicMetresPerBagUnit:0.028316846592});
  const metric = Object.freeze({long:'m', short:'cm', bulk:'m³', bag:'L',
    metresPerLong:1, metresPerShort:0.01, cubicMetresPerBulk:1, cubicMetresPerBagUnit:0.001});
  const shapes = ['slab','footing','column','curb','stairs'];
  const finite = Number.isFinite;
  const within = (n,max) => finite(n) && n >= 0 && n <= max;
  const positive = n => finite(n) && n > 0;
  const cost = n => finite(n) && n >= 0;
  function fail(code) { throw Object.assign(new Error(code), {code}); }
  function units(system) {
    if (system==='us') return us;
    if (system==='metric') return metric;
    fail('units');
  }

  // Mirror parseAmount in the native app. "1,200" could mean 1200 or 1.2.
  function parse(input) {
    if (typeof input!=='string') return null;
    let s = input.trim();
    if (s.includes(',')) {
      if (/^[1-9]\d{0,2},\d{3}$/.test(s)) return null;
      if (/^[1-9]\d{0,2}(,\d{3})+(\.\d+)?$/.test(s)) s=s.replaceAll(',', '');
      else if (/^[1-9]\d{0,2}(\.\d{3})+,\d+$/.test(s)) s=s.replaceAll('.', '').replace(',', '.');
      else if (/^\d*,\d*$/.test(s)) s=s.replace(',', '.');
      else return null;
    }
    if (!/^(\d+\.?\d*|\.\d+)$/.test(s)) return null;
    const n = Number(s);
    return within(n,1e9) ? n : null;
  }

  // Binary spacing, as in Swift's Double.ulp. Avoid a false extra bag
  // when a whole-number order crosses a unit conversion boundary.
  const bits = new DataView(new ArrayBuffer(8));
  function ulp(value) {
    bits.setFloat64(0,value);
    const exponent = (bits.getUint16(0) >>> 4) & 2047;
    return exponent===0 ? Number.MIN_VALUE : 2**(exponent-1075);
  }
  function ceilUnits(ratio) {
    if (!(ratio > 0 && ratio <= 1e9)) fail('scale');
    return Math.max(1, Math.ceil(ratio - 8*ulp(ratio)));
  }
  function cents(value) {
    const scaled = Math.abs(value)*100;
    return Math.sign(value)*Math.round(scaled + 4*ulp(scaled))/100;
  }

  function line(shape='slab') {
    const ft=us.metresPerLong, inch=us.metresPerShort;
    const item = {name:'',shape,first:null,second:null,depth:null,count:1,steps:3,wastePercent:10};
    switch (shape) {
      case 'slab': return Object.assign(item, {first:18*ft, second:12*ft, depth:4*inch});
      case 'stairs': return Object.assign(item, {first:4*ft, second:12*inch, depth:6*inch});
      case 'column': return Object.assign(item, {first:3*ft, second:12*inch});
      case 'curb': return Object.assign(item, {first:12*ft, second:6*inch, depth:8*inch});
      case 'footing': return Object.assign(item, {first:18*ft, second:16*inch, depth:8*inch});
      default: fail('dimensions');
    }
  }
  function blank() {
    return {title:'',client:'',contractor:'',units:'us',supply:'truck',
      lines:[{...line(),first:null,second:null,depth:null}],
      bars:0,barCost:0,panels:0,panelCost:0,yieldM3:0.6*us.cubicMetresPerBagUnit,
      bulkPerM3:0,bagCost:0,laborCost:0,markupPercent:0,deliveryCost:0,minimumM3:0,incrementM3:0};
  }
  function sample() {
    return {...blank(), title:'Cedar House',client:'Morgan Ellis',contractor:'Fieldstone Concrete',
      lines:[{...line('slab'),name:'Patio'},{...line('stairs'),name:'Entry steps'},
             {...line('column'),name:'Gate posts',count:2}],
      bulkPerM3:150/us.cubicMetresPerBulk, bagCost:6,
      minimumM3:3*us.cubicMetresPerBulk,incrementM3:0.25*us.cubicMetresPerBulk,
      deliveryCost:95,bars:8,barCost:6.5,panels:4,panelCost:14,laborCost:450,markupPercent:15};
  }

  function net(item) {
    if (!item || !shapes.includes(item.shape)) fail('dimensions');
    const {shape,first:a,second:b,depth,count,steps}=item;
    if (!positive(a) || !positive(b) || (shape!=='column' && !positive(depth))) fail('dimensions');
    if (!Number.isInteger(count) || count<1 || count>999) fail('count');
    let volume;
    if (shape==='column') volume=Math.PI*b*b*0.25*a;
    else if (shape==='stairs') {
      if (!Number.isInteger(steps) || steps<1 || steps>100) fail('steps');
      volume=a*b*depth*(steps*(steps+1))/2;
    } else volume=a*b*depth;
    const v=volume*count;
    if (!(v>=1e-6 && v<=1e6)) fail('scale');
    return v;
  }
  function withAllowance(item,v) {
    if (!within(item.wastePercent,100)) fail('waste');
    const amount=v*(1 + item.wastePercent/100);
    if (amount>1e6) fail('scale');
    return amount;
  }
  function order(item) { return withAllowance(item,net(item)); }

  function sum(values) {
    let s=0, c=0;
    for (const x of values) {
      const y=x-c, t=s+y;
      c=(t-s)-y;
      s=t;
    }
    return s;
  }
  function extra(qty,rate) {
    if (!Number.isInteger(qty) || !within(qty,1e6) || !cost(rate)) fail('extras');
    return qty*rate;
  }
  function calc(job) {
    if (!job || !Array.isArray(job.lines) || !job.lines.length || job.lines.length>50) fail('lines');
    units(job.units);
    if (job.supply!=='truck' && job.supply!=='bag') fail('supply');
    const nets=[], orders=[];
    for (const [index,item] of job.lines.entries()) {
      try {
        const v=net(item);
        nets.push(v);
        orders.push(withAllowance(item,v));
      } catch (error) {
        error.index=index;
        throw error;
      }
    }
    const netM3=sum(nets), required=sum(orders);
    if (required>1e6) fail('scale');
    if (!positive(job.yieldM3)) fail('yield');
    if (!within(job.minimumM3,1e6)) fail('minimum');
    if (!within(job.incrementM3,1e6)) fail('increment');
    if (!cost(job.deliveryCost)) fail('delivery');
    if (![job.bulkPerM3,job.bagCost,job.laborCost].every(cost) || !within(job.markupPercent,500)) fail('price');

    // One load, one allowance per line, one procurement rounding per job.
    const bags=ceilUnits(required/job.yieldM3);
    const target=Math.max(required,job.minimumM3);
    const truckM3=job.incrementM3 ? ceilUnits(target/job.incrementM3)*job.incrementM3 : target;
    if (truckM3>1e6) fail('scale');
    const rawTruck=truckM3*job.bulkPerM3, rawBags=bags*job.bagCost;
    const rawBars=extra(job.bars,job.barCost), rawForms=extra(job.panels,job.panelCost);
    if (Math.max(rawTruck+job.deliveryCost,rawBags)+rawBars+rawForms+job.laborCost>1e9) fail('scale');

    const truck=job.supply==='truck';
    const truckCost=cents(cents(rawTruck)+cents(job.deliveryCost)), bagsCost=cents(rawBags);
    const concrete=truck ? cents(rawTruck) : bagsCost;
    const delivery=truck ? cents(job.deliveryCost) : 0;
    const rebar=cents(rawBars), forms=cents(rawForms), labor=cents(job.laborCost);
    const materials=cents(concrete+rebar+forms);
    const baseCost=cents(materials+delivery+labor);
    const markup=cents(baseCost*job.markupPercent/100);
    const total=cents(baseCost+markup);
    const priced=(truck ? job.bulkPerM3 : job.bagCost)>0;
    return {net:netM3,order:required,bags,concrete,rebar,forms,materials,labor,markup,total,
      truckM3,truckCost,bagsCost,delivery,baseCost,priced};
  }
  return {sample,blank,line,net,order,calc,units,parse,cents};
}
