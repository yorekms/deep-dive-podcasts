'use strict';
// One dedicated, in-memory scientific engine per tab.
const cdn='https://cdn.jsdelivr.net/pyodide/v0.27.5/full/';
let py,dispatch,read;
async function boot(progress){
  progress('Loading the Python runtime');
  importScripts(cdn+'pyodide.js');
  py=await loadPyodide({indexURL:cdn});
  progress('Loading statistics and figure tools');
  await py.loadPackage(['numpy','pandas','scipy','statsmodels','matplotlib','sqlite3','lzma']);
  const root='/opt/statweave_pkg';
  py.FS.mkdirTree(root);
  for(const url of ['../statweave_py_bundle.zip?v=108','./practice.zip?v=3']){
    const r=await fetch(url);
    if(!r.ok)throw Error('Could not download the analysis software. Try again.');
    py.unpackArchive(await r.arrayBuffer(),'zip',{extractDir:root});
  }
  py.runPython("import sys; sys.path.insert(0, '/opt/statweave_pkg')");
}
function bytes(study,key,ext){
  const proxy=read(study,key,ext);
  try{return proxy.toJs().slice();}finally{proxy.destroy();}
}
onmessage=async ({data:m})=>{
  const {id,action,study}=m,progress=progress=>postMessage({id,progress});
  try{
    if(action==='init'){
      await boot(progress);
      postMessage({id,ready:true});return;
    }
    if(action==='open'){
      progress('Checking measurements and rebuilding the three studies');
      py.FS.mkdirTree('/practice');
      for(const [n,f] of Object.entries(m.files)){
        if(!/^[a-zA-Z0-9_.-]+\.(svg|zip)$/.test(n))throw Error('Unexpected export');
        py.FS.writeFile('/practice/'+n,f);
      }
      py.runPython('from browser_lab import dispatch, get_bytes');
      for(const n of Object.keys(m.files))py.FS.unlink('/practice/'+n);
      dispatch=py.globals.get('dispatch');read=py.globals.get('get_bytes');
      postMessage({id,ready:true});return;
    }
    if(action==='save'){
      const zip=bytes(study,'session','zip');
      postMessage({id,zip},[zip.buffer]);return;
    }
    const result=JSON.parse(dispatch(JSON.stringify(m)));
    if(result.figures){
      result.files={};
      for(const [k,formats] of Object.entries(result.figures)){
        for(const f of formats)result.files[k+'.'+f]=bytes(study,k,f);
      }
    }
    postMessage({id,result});
  }catch(e){
    console.error(e);
    postMessage({id,error:String(e.message||e).trim().split('\n').pop()});
  }
};
