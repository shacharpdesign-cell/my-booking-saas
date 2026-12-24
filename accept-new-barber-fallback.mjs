const anon='eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0';
const digest=await crypto.subtle.digest('SHA-256',new TextEncoder().encode('new-second-candidate-token'));
const tokenHash=Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,'0')).join('');
const response=await fetch('http://127.0.0.1:55421/rest/v1/rpc/public_accept_availability_offer',{method:'POST',headers:{apikey:anon,'content-type':'application/json'},body:JSON.stringify({p_token_hash:tokenHash})});
console.log(JSON.stringify({status:response.status,tokenHash,result:await response.json()},null,2));
