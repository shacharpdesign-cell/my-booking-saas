import fs from 'node:fs';
const text=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const c=Object.fromEntries(text.trim().split(/\r?\n/).map(l=>{const i=l.indexOf('=');return[l.slice(0,i),l.slice(i+1)]}));
const anon='eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0';
const login=await fetch('http://127.0.0.1:55421/auth/v1/token?grant_type=password',{method:'POST',headers:{apikey:anon,'content-type':'application/json'},body:JSON.stringify({email:c.Email,password:c.Password})});
const s=await login.json();
const h={apikey:anon,Authorization:`Bearer ${s.access_token}`,'content-type':'application/json'};
async function rpc(name,body){const r=await fetch(`http://127.0.0.1:55421/rest/v1/rpc/${name}`,{method:'POST',headers:h,body:JSON.stringify(body)});return {status:r.status,data:await r.json()}}
async function hashToken(token){const digest=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(token));return Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,'0')).join('')}
const opportunity='3e2b89b6-d784-4d59-93ff-88208fc2111c';
const firstToken='new-first-candidate-token';
const secondToken='new-second-candidate-token';
const firstHash=await hashToken(firstToken); const secondHash=await hashToken(secondToken);
const first=await rpc('owner_create_availability_offer',{p_waitlist_request_id:'d1900001-0000-4000-8000-000000000001',p_opportunity_id:opportunity,p_token_hash:firstHash,p_service_id:'e1100001-0000-4000-8000-000000000001',p_session_id:null,p_appointment_date:'2026-12-29',p_appointment_start:'16:15',p_appointment_end:'17:00',p_expires_at:new Date(Date.now()+1000).toISOString()});
await new Promise(resolve=>setTimeout(resolve,1500));
const headersPublic={apikey:anon,'content-type':'application/json'};
const firstAccept=await fetch('http://127.0.0.1:55421/rest/v1/rpc/public_accept_availability_offer',{method:'POST',headers:headersPublic,body:JSON.stringify({p_token_hash:firstHash})});
const firstResult=await firstAccept.json();
const second=await rpc('owner_create_availability_offer',{p_waitlist_request_id:'d1900001-0000-4000-8000-000000000002',p_opportunity_id:opportunity,p_token_hash:secondHash,p_service_id:'e1100001-0000-4000-8000-000000000001',p_session_id:null,p_appointment_date:'2026-12-29',p_appointment_start:'16:15',p_appointment_end:'17:00',p_expires_at:new Date(Date.now()+48*60*60*1000).toISOString()});
const secondAccept=await fetch('http://127.0.0.1:55421/rest/v1/rpc/public_accept_availability_offer',{method:'POST',headers:headersPublic,body:JSON.stringify({p_token_hash:secondHash})});
const secondResult=await secondAccept.json();
console.log(JSON.stringify({firstOffer:first,firstExpiredResult:firstResult,secondOffer:second,secondAcceptedResult:secondResult},null,2));
