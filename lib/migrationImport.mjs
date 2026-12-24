export function normalizeIsraeliPhoneForImport(value) {
  const digits=String(value||'').replace(/[^0-9]/g,'');
  if(digits.startsWith('972')) return `+${digits}`;
  if(digits.startsWith('05')&&digits.length===10) return `+972${digits.slice(1)}`;
  if(digits.startsWith('5')&&digits.length===9) return `+972${digits}`;
  return null;
}

export function parseCsvRows(text) {
  const rows=[]; let row=[]; let field=''; let quoted=false;
  for(let i=0;i<String(text||'').length;i++){
    const char=text[i];
    if(char==='"'){ if(quoted&&text[i+1]==='"'){field+='"';i++;} else quoted=!quoted; }
    else if(char===','&&!quoted){ row.push(field.trim()); field=''; }
    else if((char==='\n'||char==='\r')&&!quoted){ if(char==='\r'&&text[i+1]==='\n')i++; row.push(field.trim()); if(row.some(Boolean)) rows.push(row); row=[]; field=''; }
    else field+=char;
  }
  if(field||row.length){row.push(field.trim());if(row.some(Boolean))rows.push(row);}
  return rows;
}

export function validateCustomerImport(text, existingPhones = []) {
  const rows=parseCsvRows(text);
  if(!rows.length) return {valid:false,reason:'EMPTY',preview:[],errors:['הקובץ ריק']};
  const normalizedHeader=rows[0].map(value=>value.toLowerCase().replace(/[^a-zא-ת]/g,''));
  const nameIndex=normalizedHeader.findIndex(value=>value.includes('name')||value.includes('שם')); 
  const phoneIndex=normalizedHeader.findIndex(value=>value.includes('phone')||value.includes('טלפון'));
  if(nameIndex<0||phoneIndex<0) return {valid:false,reason:'HEADER',preview:[],errors:['נדרשות עמודות שם וטלפון']};
  const seen=new Set(existingPhones.map(normalizeIsraeliPhoneForImport).filter(Boolean));
  const preview=[]; const errors=[];
  for(let index=1;index<rows.length;index++){
    const row=rows[index]; const name=String(row[nameIndex]||'').trim(); const phone=normalizeIsraeliPhoneForImport(row[phoneIndex]);
    let reason=null;
    if(!name||name.length>80) reason='INVALID_NAME';
    else if(!phone) reason='INVALID_PHONE';
    else if(seen.has(phone)) reason='DUPLICATE';
    if(!reason) seen.add(phone);
    preview.push({row:index+1,name,phone,reason});
    if(reason) errors.push(`שורה ${index+1}: ${reason==='DUPLICATE'?'לקוח כפול':reason==='INVALID_PHONE'?'טלפון לא תקין':'שם לא תקין'}`);
  }
  return {valid:errors.length===0,reason:errors.length?'VALIDATION_ERRORS':'OK',preview,errors};
}

export function validateAppointmentImport(rows, existingAppointments = []) {
  const seen=new Set(existingAppointments.map(item=>`${item.profileId}|${item.startTime}|${item.endTime}`));
  return rows.map((row,index)=>{
    const start=new Date(row.startTime); const end=new Date(row.endTime);
    let reason=null;
    if(!row.customerName||!row.phone||!row.serviceId) reason='MISSING_FIELD';
    else if(!Number.isFinite(start.getTime())||!Number.isFinite(end.getTime())||end<=start) reason='INVALID_TIME';
    else if(seen.has(`${row.profileId}|${row.startTime}|${row.endTime}`)) reason='CONFLICT';
    if(!reason) seen.add(`${row.profileId}|${row.startTime}|${row.endTime}`);
    return {row:index+1,...row,reason};
  });
}
