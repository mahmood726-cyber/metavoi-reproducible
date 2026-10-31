'use strict';
const fs=require('node:fs'),path=require('node:path'),vm=require('node:vm'),crypto=require('node:crypto');
const root=path.resolve(__dirname,'..');
const html=fs.readFileSync(path.join(root,'app/original/metavoi.html'),'utf8');
const match=html.match(/  function xoshiro128ss\(seed\) \{[\s\S]*?return \{ next, nextGaussian \};\s*\}/);
if(!match) throw Error('Page PRNG function not found');
const factory=vm.runInNewContext('('+match[0]+')');
const uniforms={};for(const seed of [42,71,1041]) {const rng=factory(seed);uniforms[seed]=Array.from({length:20000},()=>rng.next());}
const rng=factory(42);const normals=Array.from({length:5000},()=>rng.nextGaussian());
const output={source_sha256:crypto.createHash('sha256').update(match[0]).digest('hex'),uniforms,normals};
fs.writeFileSync(path.join(__dirname,'prng_reference_node.json'),JSON.stringify(output)+'\n');
console.log('Wrote 60000 uniforms and 5000 normals from the unmodified page PRNG. R parity is pending.');

// Lightweight development check of the GF(2) layout used by the R port.
// This is NOT an R parity test: analysis/test_prng.R remains mandatory.
const xor=(a,b)=>(a%65536 ^ b%65536)+65536*((Math.floor(a/65536)) ^ Math.floor(b/65536));
const rot=(x,k)=>(x%2**(32-k))*2**k+Math.floor(x/2**(32-k));
const step=s=>{s=s.slice();const t=s[1]%2**23*512;s[2]=xor(s[2],s[0]);s[3]=xor(s[3],s[1]);s[1]=xor(s[1],s[2]);s[0]=xor(s[0],s[3]);s[2]=xor(s[2],t);s[3]=rot(s[3],11);return s};
const apply=(s,T)=>{let out=[0,0,0,0];for(let w=0;w<4;w++)for(let b=0;b<32;b++)if(Math.floor(s[w]/2**b)%2)out=out.map((v,k)=>xor(v,T[w*32+b][k]));return out};
let T=Array.from({length:128},(_,i)=>step(Array.from({length:4},(_,w)=>w===Math.floor(i/32)?2**(i%32):0)));
for(let i=0;i<8;i++) T=T.map(s=>apply(s,T)); // T^256
for(const seed of [42,71,1041]) {
 let starts=[[seed,xor(seed,0x6c078965),xor(seed,0x714ac2e1),xor(seed,0x48e7dc55)]];
 while(starts.length<Math.ceil(20000/256))starts.push(apply(starts.at(-1),T));
 let out=[];for(let s of starts)for(let j=0;j<256;j++){out.push(rot(s[1]*5%2**32,7)*9%2**32/2**32);s=step(s)}
 if(!out.slice(0,20000).every((v,i)=>v===uniforms[seed][i]))throw Error('GF(2) development cross-check failed for seed '+seed);
}
console.log('Node development check: GF(2) jump layout and 16-bit XOR match 60000 page uniforms exactly.');
