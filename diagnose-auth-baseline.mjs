import fs from 'node:fs';

const isolatedUrl='http://127.0.0.1:55421';
const anon='eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0';

function parseCredentialFile(path) {
  if(!fs.existsSync(path)) return null;
  return Object.fromEntries(fs.readFileSync(path,'utf8').trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return i<0?[line,'']:[line.slice(0,i),line.slice(i+1)]}).filter(([key])=>key));
}

async function probe(name,credential) {
  if(!credential?.Email||!credential?.Password) return {name,status:'SKIPPED',message:'credential file unavailable'};
  try {
    const response=await fetch(`${isolatedUrl}/auth/v1/token?grant_type=password`,{method:'POST',headers:{apikey:anon,Authorization:`Bearer ${anon}`,'content-type':'application/json'},body:JSON.stringify({email:credential.Email,password:credential.Password})});
    const text=await response.text(); let body; try{body=JSON.parse(text);}catch{body:text;}
    const errorCode=body?.code||body?.error_code||null; const message=body?.msg||body?.message||body?.error||null;
    return {name,status:response.status,errorCode,message,userId:body?.user?.id||null,authSuccess:Boolean(body?.access_token&&body?.refresh_token&&body?.user)};
  } catch(error) { return {name,status:'NODE_ERROR',errorCode:null,message:error instanceof Error?error.message:String(error),stack:error instanceof Error?error.stack:null}; }
}

const barber=parseCredentialFile('C:\\secure-release\\isolated-smart-fill-owner.txt');
const beauty=parseCredentialFile('C:\\secure-release\\isolated-beauty-sprint-20261224-owner.txt');
const barberProbe=await probe('A_BARBER_EXISTING',barber);
const beautyProbe=await probe('B_BEAUTY_EXISTING',beauty);

async function signupProbe(name,businessType) {
  const unique=Date.now().toString(36);
  const email=`${name.toLowerCase().replace('_','-')}-${unique}@example.test`;
  const password=`Diagnostic${unique}!`;
  try {
    const response=await fetch(`${isolatedUrl}/auth/v1/signup`,{method:'POST',headers:{apikey:anon,Authorization:`Bearer ${anon}`,'content-type':'application/json'},body:JSON.stringify({email,password,data:{booking_signup:{business_name:`Diagnostic ${name}`,slug:`diagnostic-${unique}`,business_type:businessType}}})});
    const text=await response.text();let body;try{body=JSON.parse(text);}catch{body=text;}
    return {name,status:response.status,errorCode:body?.code||body?.error_code||null,message:body?.msg||body?.message||body?.error||null,userId:body?.user?.id||body?.id||null,confirmationSent:Boolean(body?.user),emailConfirmedAt:body?.user?.email_confirmed_at||body?.email_confirmed_at||null};
  } catch(error) { return {name,status:'NODE_ERROR',errorCode:null,message:error instanceof Error?error.message:String(error),stack:error instanceof Error?error.stack:null}; }
}

const barberSignup=await signupProbe('C_BARBER_FRESH','barber');
const beautySignup=await signupProbe('D_BEAUTY_FRESH','beauty');
console.log(JSON.stringify({runtime:{nextPublicSupabaseUrl:process.env.NEXT_PUBLIC_SUPABASE_URL||null,app:'http://127.0.0.1:3188',auth:isolatedUrl,diagnosticOnly:true},probes:{barberProbe,beautyProbe,barberSignup,beautySignup}},null,2));
