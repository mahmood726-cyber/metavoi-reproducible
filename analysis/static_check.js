'use strict';
const fs=require('node:fs'),path=require('node:path');const root=path.resolve(__dirname,'..');
const files=['validate.R',...fs.readdirSync(path.join(root,'R')).filter(x=>x.endsWith('.R')).map(x=>'R/'+x),...fs.readdirSync(__dirname).filter(x=>x.endsWith('.R')).map(x=>'analysis/'+x)];
for(const file of files){
 const src=fs.readFileSync(path.join(root,file),'utf8');if(!src.startsWith('.libPaths('))throw Error(file+': missing library bootstrap');
 const stack=[];let quote=null,comment=false,escape=false,line=1;
 for(const ch of src){
  if(ch==='\n'){line++;comment=false;}if(comment)continue;
  if(quote){if(escape){escape=false;continue;}if(ch==='\\'){escape=true;continue;}if(ch===quote)quote=null;continue;}
  if(ch==='#'){comment=true;continue;}if(['"',"'"].includes(ch)||ch.charCodeAt(0)===96){quote=ch;continue;}
  if('([{'.includes(ch))stack.push([ch,line]);
  if(')]}'.includes(ch)){const a=stack.pop();if(!a||'([{'.indexOf(a[0])!==')]}'.indexOf(ch))throw Error(file+': delimiter mismatch at '+line);}
 }
 if(quote||stack.length)throw Error(file+': unterminated string/delimiter '+JSON.stringify(stack));
 console.log(file+': library bootstrap and lexical delimiters OK');
}
const ref=JSON.parse(fs.readFileSync(path.join(__dirname,'prng_reference_node.json')));
if(Object.values(ref.uniforms).some(x=>x.length!==20000)||ref.normals.length!==5000)throw Error('Reference fixture shape');
console.log('Static checks passed. This checks delimiters, NOT R syntax or runtime semantics. No R process was launched.');
