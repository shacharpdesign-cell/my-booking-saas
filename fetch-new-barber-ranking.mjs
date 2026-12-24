import fs from 'node:fs';
const text=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const c=Object.fromEntries(text.trim().split(/\r?\n/).map(l=>{const i=l.indexOf('=');return[l.slice(0,i),l.slice(i+1)]}));
const anon='eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0';
const login=await fetch('http://127.0.0.1:55421/auth/v1/token?grant_type=password',{method:'POST',headers:{apikey:anon,'content-type':'application/json'},body:JSON.stringify({email:c.Email,password:c.Password})});
const s=await login.json();
const opportunity='3e2b89b6-d784-4d59-93ff-88208fc2111c';
const r=await fetch('http://127.0.0.1:55421/rest/v1/rpc/barber_smart_fill_rank_customers',{method:'POST',headers:{apikey:anon,Authorization:`Bearer ${s.access_token}`,'content-type':'application/json'},body:JSON.stringify({p_opportunity_id:opportunity})});
console.log(JSON.stringify({status:r.status,opportunity,ranked:await r.json()},null,2));
