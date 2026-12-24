'use client';
import React, { useMemo, useState } from 'react';
import { getSupabase } from '../../lib/supabase';
import { validateAppointmentImport, validateCustomerImport } from '../../lib/migrationImport.mjs';

export default function CustomerMigrationPanel({ profileId, services }: { profileId:string; services:Array<{id:string;name:string;is_active:boolean|null}> }) {
  const [kind,setKind]=useState<'customers'|'appointments'>('customers');
  const [sourceName,setSourceName]=useState('');
  const [preview,setPreview]=useState<Array<Record<string,unknown>>>([]);
  const [errors,setErrors]=useState<string[]>([]);
  const [message,setMessage]=useState('');
  const [committing,setCommitting]=useState(false);

  const validCount=useMemo(()=>preview.filter(row=>!row.reason).length,[preview]);

  async function readFile(file:File|null) {
    setMessage(''); setErrors([]); setPreview([]); setSourceName(file?.name||'');
    if(!file)return;
    if(file.size>5*1024*1024){setErrors(['גודל הקובץ חורג מ־5MB']);return;}
    const text=await file.text();
    if(kind==='customers'){
      const result=validateCustomerImport(text,[]); setPreview(result.preview as Array<Record<string,unknown>>); setErrors(result.errors);
    } else {
      const lines=text.replace(/^\uFEFF/,'').split(/\r?\n/).filter(Boolean);
      const headers=lines.shift()?.split(',').map(value=>value.trim())||[];
      const nameIndex=headers.findIndex(value=>/שם|name/i.test(value)); const phoneIndex=headers.findIndex(value=>/טלפון|phone/i.test(value)); const serviceIndex=headers.findIndex(value=>/שירות|service/i.test(value)); const startIndex=headers.findIndex(value=>/התחלה|start/i.test(value)); const endIndex=headers.findIndex(value=>/סיום|end/i.test(value));
      if([nameIndex,phoneIndex,serviceIndex,startIndex,endIndex].some(index=>index<0)){setErrors(['נדרשות עמודות: שם, טלפון, שירות, התחלה, סיום']);return;}
      const activeServices=services.filter(service=>service.is_active);
      const rows=lines.map(line=>{const cells=line.split(',').map(value=>value.trim());const service=activeServices.find(item=>item.name===cells[serviceIndex]);return {profileId,customerName:cells[nameIndex],phone:cells[phoneIndex],serviceId:service?.id||'',startTime:cells[startIndex],endTime:cells[endIndex]};});
      const result=validateAppointmentImport(rows,[]);setPreview(result as Array<Record<string,unknown>>);
      setErrors(result.filter((row:{reason:string|null})=>row.reason).map((row:{row:number;reason:string|null})=>`שורה ${row.row}: ${row.reason==='CONFLICT'?'התנגשות תור':row.reason==='INVALID_TIME'?'מועד לא תקין':'שדה חסר'}`));
    }
  }

  async function commitImport() {
    if(!preview.length||errors.length||committing)return;
    setCommitting(true);setMessage('');
    try{
      const supabase=getSupabase();
      if(kind==='customers'){
        const rows=preview.map(row=>({name:row.name,phone:row.phone}));
        const {data,error}=await supabase.rpc('owner_import_customers',{p_source_name:sourceName||'customers.csv',p_rows:rows});
        if(error)throw error;setMessage(`ייבוא לקוחות הושלם. ${data?.[0]?.imported_count||0} נוספו, ${data?.[0]?.duplicate_count||0} כפילויות דולגו.`);
      }else{
        const rows=preview.map(row=>({customerName:row.customerName,phone:row.phone,serviceId:row.serviceId,startTime:row.startTime,endTime:row.endTime}));
        const {data,error}=await supabase.rpc('owner_import_appointments',{p_source_name:sourceName||'appointments.csv',p_rows:rows});
        if(error)throw error;setMessage(`ייבוא תורים הושלם. ${data?.[0]?.imported_count||0} נוספו, ${data?.[0]?.conflict_count||0} התנגשות דולגה.`);
      }
    }catch{setMessage('הייבוא נכשל. לא נשמרו שורות חלקיות.');}finally{setCommitting(false);}
  }

  return <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5" dir="rtl">
    <p className="text-xs font-semibold text-[#9a8076]">המרת נתונים קיימים</p><h2 className="mt-1 text-lg font-bold text-[#4c2031]">ייבוא לקוחות ותורים</h2>
    <div className="mt-4 grid grid-cols-2 gap-2"><button type="button" onClick={()=>{setKind('customers');setPreview([]);setErrors([]);setMessage('');}} className={`min-h-11 rounded-xl border text-xs font-bold ${kind==='customers'?'border-[#5a2439] bg-[#f7eee8] text-[#5a2439]':'border-[#eadbd2] text-[#755f64]'}`}>לקוחות CSV</button><button type="button" onClick={()=>{setKind('appointments');setPreview([]);setErrors([]);setMessage('');}} className={`min-h-11 rounded-xl border text-xs font-bold ${kind==='appointments'?'border-[#5a2439] bg-[#f7eee8] text-[#5a2439]':'border-[#eadbd2] text-[#755f64]'}`}>תורים CSV</button></div>
    <label className="mt-4 grid gap-1 text-xs font-semibold">בחירת קובץ CSV/Excel<input type="file" accept=".csv,text/csv,text/plain" onChange={event=>void readFile(event.target.files?.[0]||null)} className="min-h-11 rounded-xl border px-3 py-2 text-xs" /></label>
    {preview.length>0&&<div className="mt-4 rounded-xl border border-[#eadbd2] p-3"><p className="text-xs font-bold">תצוגה מקדימה: {validCount} תקינים מתוך {preview.length}</p><div className="mt-2 max-h-52 overflow-auto"><table className="w-full text-right text-xs"><thead><tr><th className="p-2">שורה</th><th className="p-2">שם</th><th className="p-2">טלפון/מועד</th><th className="p-2">מצב</th></tr></thead><tbody>{preview.slice(0,50).map((row,index)=><tr key={index} className={row.reason?'bg-[#fff5f2]':'bg-white'}><td className="p-2">{String(row.row||index+1)}</td><td className="p-2">{String(row.name||row.customerName||'')}</td><td className="p-2">{String(row.phone||row.startTime||'')}</td><td className="p-2">{row.reason?'שגיאה/כפילות':'תקין'}</td></tr>)}</tbody></table></div></div>}
    {errors.map(error=><p key={error} role="alert" className="mt-2 rounded-lg bg-[#fff5f2] px-3 py-2 text-xs text-[#843e47]">{error}</p>)}
    {message&&<p role="status" className="mt-3 text-xs">{message}</p>}
    <button type="button" disabled={!preview.length||errors.length>0||committing} onClick={()=>void commitImport()} className="mt-4 min-h-11 w-full rounded-xl bg-[#5a2439] px-4 py-2 text-xs font-bold text-white disabled:opacity-50">{committing?'מבצע ייבוא...':'אישור והתחלת ייבוא'}</button>
  </section>;
}
