'use strict';
// Exercise the app's functions with memory-only input, dialog, storage and download adapters.
// No browser, rendering service, network or actual file downloads required.
const assert=require('node:assert/strict');
const fs=require('node:fs'), path=require('node:path');
const file=path.join(__dirname,'../preview/PourMark.html');
const source=fs.existsSync(file)
  ? [...fs.readFileSync(file,'utf8').matchAll(/<script\b[^>]*>([\s\S]*?)<\/script\s*>/gi)].at(-1)[1]
  : (()=>{throw Error('Missing PourMark.html')})();
const boot=new Function('document','window','localStorage','URL','setTimeout','clearTimeout',source+
  '\nreturn {P,get state(){return state},dismiss,draw,selectRow,setUnits,setSupply,saveJob,shelf,shelfActions,'+
  'eraseRecord,replaceJob,editJob,pickProjectUnit,applyJob,lineActions,cloneLine,editLine,chooseShape,removeLine,'+
  'refreshForm,acceptForm,editExtras,editPrices,reviewPDF,downloadPDF,explain,scrollCosts,'+
  'profitDialog,profitSet,profitLive,profitApply,targetPrice,revSummary,exampleHistory,revisionList,revisionPrompt,saveRevision,'+
  'restoreRevision,revisionDetail,revisionsOf,revStamp,comparisonNotes,grossMargin,captureRevision,backupText,readBackupText,'+
  'packLocal,unpackLocal,backupAsk,backupDownload,importBackup,confirmImport,validJob,bidBoard,bidPreview,bidApply};');
const decode=s=>s.replaceAll('&quot;','"').replaceAll('&#39;',"'").replaceAll('&lt;','<').replaceAll('&gt;','>').replaceAll('&amp;','&');
function session(storage={},blocked=false) {
  const nodes={},downloads=[],blobs=new Map();
  function get(id){
    return nodes[id]??={value:'',open:false,html:'',textContent:'',scrollIntoView(){},
      parentElement:{classList:{toggle(){}}}, close(){this.open=false},showModal(){this.open=true},
      get innerHTML(){return this.html},
      set innerHTML(html){
        this.html=html;
        for(const [,action] of html.matchAll(/\bon(?:click|input|change)="([^"]+)"/g)){
          const code=decode(action);
          new Function(code);
          const fn=code.match(/^(\w+)\(/)?.[1];
          if(fn)assert(source.includes('function '+fn+'('),'Undefined action '+code);
        }
        if(id==='modal'){
          for(const name of Object.keys(nodes))if(name.startsWith('f_'))delete nodes[name];
          get('errbox').textContent='';
          for (const [,name,value] of html.matchAll(/<input[^>]*\bid="(f_\w+)"[^>]*\bvalue="([^"]*)"/g))get(name).value=decode(value);
        }
      }};
  }
  const storageAdapter={
    getItem:k=>storage[k]??null,
    setItem(k,v){if(blocked)throw Error('quota');storage[k]=v}
  };
  const urls={createObjectURL(b){const id='memory-'+blobs.size;blobs.set(id,b);return id},revokeObjectURL(k){blobs.delete(k)}};
  const document={getElementById:get,body:{appendChild(){}},createElement(tag){
    assert.equal(tag,'a');
    return {click(){downloads.push({filename:this.download,blob:blobs.get(this.href)})},remove(){}};
  }};
  const api=boot(document,{innerWidth:390,scrollTo(){}},storageAdapter,urls,()=>0,()=>{});
  return Object.assign(api,{storage,downloads,get,modal:get('modal'),html:()=>get('root').innerHTML,
    fields(values){for(const [name,value] of Object.entries(values)){
      assert(nodes['f_'+name],'Missing input '+name);
      nodes['f_'+name].value=String(value);
    }},
    amount(){return api.P.calc(api.state.job)}
  });
}
// Decode text operators with PourMark's embedded font maps. This targets its own PDF writer.
async function exported(record){
  assert(record?.blob,'Expected an in-memory PDF');
  assert.equal(record.blob.type,'application/pdf');
  const data=Buffer.from(await record.blob.arrayBuffer()).toString('latin1');
  assert.match(data,/^%PDF-1\./);assert.match(data,/%%EOF\s*$/);
  const offset=Number(data.match(/startxref\s+(\d+)/)[1]);
  assert.equal(data.slice(offset,offset+4),'xref');
  const maps=[...data.matchAll(/begincmap([\s\S]*?)endcmap/g)].map(([,body])=>
    new Map([...body.matchAll(/<([0-9a-f]{4})>\s*<([0-9a-f]{4})>/gi)].map(([,k,v])=>[parseInt(k,16),String.fromCharCode(parseInt(v,16))])));
  assert(maps.length>=2);
  return [...data.matchAll(/BT \/F(\d+) [^\n]*?Tm <([0-9a-f]+)> Tj ET/gi)].map(([,f,msg])=>
    msg.match(/.{4}/g).map(k=>maps[f].get(parseInt(k,16))).join('')).join('\n');
}

module.exports={session,exported};
