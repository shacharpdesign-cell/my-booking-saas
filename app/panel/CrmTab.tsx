'use client';
import React, { useMemo, useState } from 'react';

type CrmAppointment = {
  customer_name: string;
  customer_phone: string | null;
  status?: string | null;
  payment_status?: string | null;
  services?: { price: number | null } | null;
};
type CustomerSummary = { name: string; phone: string; appointments: number; completed: number; cancelled: number; noshow: number; recordedRevenue: number };

export default function CrmTab({ appointments, requestDataAction }: { appointments: CrmAppointment[]; requestDataAction?: (type:'export'|'deletion'|'correction', details:string) => Promise<void> }) {
  const [query, setQuery] = useState('');
  const [deletionReason, setDeletionReason] = useState('');
  const [requestMessage, setRequestMessage] = useState('');
  const clients = useMemo(() => {
    const map: Record<string, CustomerSummary> = Object.create(null);
    appointments.forEach((appointment) => {
      const phone = appointment.customer_phone;
      if (!phone || phone === '---') return;
      if (!map[phone]) map[phone] = { name:appointment.customer_name, phone, appointments:0, completed:0, cancelled:0, noshow:0, recordedRevenue:0 };
      const customer = map[phone];
      customer.appointments += 1;
      if (appointment.status === 'completed') {
        customer.completed += 1;
        if (appointment.payment_status === 'captured') customer.recordedRevenue += Number(appointment.services?.price || 0);
      }
      if (appointment.status === 'cancelled') customer.cancelled += 1;
      if (appointment.status === 'no_show' || appointment.status === 'noshow') customer.noshow += 1;
    });
    return Object.values(map).filter((customer) => customer.name.includes(query) || customer.phone.includes(query));
  }, [appointments, query]);

  function exportCsv() {
    const header = '\uFEFFשם,טלפון,תורים,הושלמו,בוטלו,אי-הגעה,הכנסה שנרשמה\n';
    const body = clients.map((customer) => [customer.name,customer.phone,customer.appointments,customer.completed,customer.cancelled,customer.noshow,customer.recordedRevenue].join(',')).join('\n');
    const blob = new Blob([header + body], { type:'text/csv;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a'); link.href = url; link.download = 'customers.csv'; link.click(); URL.revokeObjectURL(url);
  }

  return (
    <div className="space-y-4 text-right" dir="rtl">
      <div className="flex flex-wrap items-center justify-between gap-3"><label className="grid flex-1 gap-1 text-xs font-semibold">חיפוש לקוח<input value={query} onChange={(event) => setQuery(event.target.value)} placeholder="שם או טלפון" className="min-h-11 rounded-xl border px-3" /></label><button type="button" onClick={exportCsv} disabled={!clients.length} className="min-h-11 rounded-xl border border-[#d9c8bd] px-4 py-2 text-xs font-bold disabled:opacity-50">ייצוא CSV</button></div>
      <div className="grid gap-3 rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4 sm:grid-cols-[1fr_auto]" dir="rtl"><label className="grid gap-1 text-xs font-semibold">בקשת מחיקה/ייצוא מבוקר<textarea value={deletionReason} onChange={(event) => setDeletionReason(event.target.value)} maxLength={1000} rows={2} className="rounded-xl border px-3 py-2" /></label><div className="flex flex-wrap items-end gap-2"><button type="button" disabled={!requestDataAction || !deletionReason.trim()} onClick={async () => { if (!requestDataAction) return; try { await requestDataAction('export', deletionReason.trim()); setRequestMessage('בקשת הייצוא נרשמה.'); setDeletionReason(''); } catch { setRequestMessage('לא ניתן לרשום בקשה כרגע.'); } }} className="min-h-11 rounded-xl border px-3 py-2 text-xs font-bold">בקשת ייצוא</button><button type="button" disabled={!requestDataAction || !deletionReason.trim()} onClick={async () => { if (!requestDataAction) return; try { await requestDataAction('deletion', deletionReason.trim()); setRequestMessage('בקשת המחיקה נרשמה ולא מחקה תורים היסטוריים באופן אוטומטי.'); setDeletionReason(''); } catch { setRequestMessage('לא ניתן לרשום בקשה כרגע.'); } }} className="min-h-11 rounded-xl border border-red-200 px-3 py-2 text-xs font-bold text-red-700">בקשת מחיקה</button></div>{requestMessage && <p role="status" className="sm:col-span-2 text-xs">{requestMessage}</p>}</div>
      {clients.length === 0 ? <div className="p-12 text-center text-neutral-400 bg-white rounded-[2rem] border font-medium text-sm">אין לקוחות התואמים לחיפוש.</div> : <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">{clients.map((customer) => (
        <article key={customer.phone} className="bg-white rounded-[2rem] p-5 border border-neutral-100 flex flex-col gap-4"><div className="flex justify-between items-start"><div><h3 className="font-black text-neutral-900 text-base">{customer.name}</h3><span className="text-xs text-neutral-400 font-mono" dir="ltr">{customer.phone}</span></div>{customer.noshow > 0 && <span className="bg-rose-50 text-rose-700 text-[10px] font-black px-2.5 py-1 rounded-lg border border-rose-100">{customer.noshow} אי-הגעה</span>}</div><div className="grid grid-cols-2 gap-2 border-t pt-3 text-center"><div className="bg-neutral-50 rounded-xl p-2.5 border"><span className="text-[10px] text-neutral-400 block mb-0.5">תורים</span><span className="text-sm font-black">{customer.appointments}</span></div><div className="bg-emerald-50/30 rounded-xl p-2.5 border border-emerald-100/30"><span className="text-[10px] text-emerald-700 block mb-0.5">הכנסה שנרשמה</span><span className="text-sm font-black text-emerald-600">₪{customer.recordedRevenue}</span></div></div></article>
      ))}</div>}
    </div>
  );
}
