import fs from 'node:fs';

const credentialText=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const credentials=Object.fromEntries(credentialText.trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return[line.slice(0,i),line.slice(i+1)]}));
const anon='eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0';
const login=await fetch('http://127.0.0.1:55421/auth/v1/token?grant_type=password',{method:'POST',headers:{apikey:anon,'content-type':'application/json'},body:JSON.stringify({email:credentials.Email,password:credentials.Password})});
if(!login.ok)throw new Error(`Login failed ${login.status}`);
const session=await login.json();
const headers={apikey:anon,Authorization:`Bearer ${session.access_token}`,'content-type':'application/json'};

async function rpc(name,body){
  const response=await fetch(`http://127.0.0.1:55421/rest/v1/rpc/${name}`,{method:'POST',headers,body:JSON.stringify(body)});
  const data=await response.text();
  return {status:response.status,data:data?JSON.parse(data):null};
}

const choices=[
  ['55c74fa4-c035-4cd8-aef1-4c5e1ceaa151','automatic_refill',null],
  ['d1700001-0000-4000-8000-000000000001','manual_refill','e1200001-0000-4000-8000-00000000008a'],
  ['e1500001-0000-4000-8000-000000000001','regular_booking',null],
  ['e1500001-0000-4000-8000-000000000002','personal_lock',null]
];

const results=[];
for(const [opportunityId,decision,customerId] of choices){
  const result=await rpc('owner_decide_cancelled_slot',{p_opportunity_id:opportunityId,p_decision:decision,p_customer_id:customerId});
  results.push({opportunityId,decision,status:result.status,data:result.data});
}

const lockResult=await rpc('owner_decide_cancelled_slot',{p_opportunity_id:'e1500001-0000-4000-8000-000000000002',p_decision:'personal_lock',p_customer_id:null});
const reopenResult=await rpc('owner_reopen_cancelled_slot',{p_opportunity_id:'e1500001-0000-4000-8000-000000000002'});
console.log(JSON.stringify({choices:results,lockResult,reopenResult},null,2));
