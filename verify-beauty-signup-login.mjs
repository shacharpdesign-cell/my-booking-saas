import crypto from 'node:crypto';

const stamp=Date.now().toString(36);
const email=`beauty-fix-${stamp}@example.test`;
const password=`BeautyFix${crypto.randomBytes(8).toString('base64url')}!`;
const signup=await fetch('http://127.0.0.1:3188/api/auth/signup',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email,password,bookingSignup:{business_name:`BEAUTY FIX ${stamp}`,slug:`beauty-fix-${stamp}`,business_type:'beauty'}})});
const signupText=await signup.text();
let signupBody;try{signupBody=JSON.parse(signupText);}catch{signupBody=signupText}
let loginStatus=null,loginBody=null;
if(signup.status===200){
  const login=await fetch('http://127.0.0.1:3188/api/auth/login',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email,password})});
  loginStatus=login.status;loginBody=(await login.text()).slice(0,500);
}
console.log(JSON.stringify({signupStatus:signup.status,signupBody:typeof signupBody==='object'?signupBody:null,loginStatus,loginBody},null,2));
