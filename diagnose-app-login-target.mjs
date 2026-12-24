const probes=[
  {name:'barber',email:'owner-4e2ddc5a1309@example.test',password:'22e405e82f175ff640a7a4d7097d1198fb83ff0acf974f1fde51ab4e4fc90a93'},
  {name:'beauty',email:'beauty-sprint-20261224@example.test',password:'BeautySprint2026!'}
];
for(const probe of probes){
  try{
    const response=await fetch('http://127.0.0.1:3188/api/auth/login',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email:probe.email,password:probe.password})});
    const text=await response.text();
    console.log(JSON.stringify({name:probe.name,status:response.status,body:text.slice(0,500)}));
  }catch(error){console.log(JSON.stringify({name:probe.name,status:'NODE_ERROR',message:error instanceof Error?error.message:String(error)}));}
}
