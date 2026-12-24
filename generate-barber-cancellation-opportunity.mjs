import fs from 'node:fs';
const text=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const credentials=Object.fromEntries(text.trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return[line.slice(0,i),line.slice(i+1)]}));
const anon='eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0';
const login=await fetch('http://127.0.0.1:55421/auth/v1/token?grant_type=password',{method:'POST',headers:{apikey:anon,'content-type':'application/json'},body:JSON.stringify({email:credentials.Email,password:credentials.Password})});
const session=await login.json();
const headers={apikey:anon,Authorization:`Bearer ${session.access_token}`,'content-type':'application/json'};
const response=await fetch('http://127.0.0.1:55421/rest/v1/rpc/growth_owner_generate_opportunities',{method:'POST',headers,body:JSON.stringify({p_from:'2026-07-01',p_through:'2026-12-31'})});
console.log(JSON.stringify({status:response.status,data:await response.json()},null,2));
