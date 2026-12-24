'use client';
import React, { useState } from 'react';
import { createWeeklyHoursDraft, isValidWeeklyHours } from '../../lib/weeklyHours.mjs';

const DAYS_NAMES = ['ראשון', 'שני', 'שלישי', 'רביעי', 'חמישי', 'שישי', 'שבת'];

type WorkingInterval = { start: string; end: string };
type DaySetting = { is_open: boolean; start: string; end: string; intervals: WorkingInterval[]; [key: string]: unknown };
type AvailabilityException = { id?: string; kind: string; starts_on: string; ends_on?: string | null; start_time?: string | null; end_time?: string | null; weekday?: number | null; note?: string | null };
type BookingPolicy = { leadTimeMinutes: number; advanceBookingDays: number; bufferMinutes: number; rescheduleNoticeHours: number };
type SettingsProps = {
  weeklyHours: unknown;
  saveWeeklyHours: (weeklyHours: Record<string, DaySetting>) => Promise<void>;
  availabilityExceptions?: AvailabilityException[];
  saveAvailabilityException?: (exception: AvailabilityException) => Promise<void>;
  deleteAvailabilityException?: (id: string) => Promise<void>;
  bookingPolicy?: BookingPolicy;
  saveBookingPolicy?: (policy: BookingPolicy) => Promise<void>;
};

export default function SettingsTab({ weeklyHours, saveWeeklyHours, availabilityExceptions = [], saveAvailabilityException, deleteAvailabilityException, bookingPolicy = { leadTimeMinutes:0, advanceBookingDays:90, bufferMinutes:0, rescheduleNoticeHours:24 }, saveBookingPolicy }: SettingsProps) {
  const [schedule, setSchedule] = useState<Record<string, DaySetting>>(
    () => createWeeklyHoursDraft(weeklyHours) || {},
  );
  const invalidSchedule = !isValidWeeklyHours(schedule);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState<{ error: boolean; text: string } | null>(null);
  const [exceptionKind, setExceptionKind] = useState('closed_day');
  const [exceptionStart, setExceptionStart] = useState('');
  const [exceptionEnd, setExceptionEnd] = useState('');
  const [exceptionTimeStart, setExceptionTimeStart] = useState('12:00');
  const [exceptionTimeEnd, setExceptionTimeEnd] = useState('14:00');
  const [exceptionNote, setExceptionNote] = useState('');
  const [exceptionSaving, setExceptionSaving] = useState(false);
  const [policyDraft, setPolicyDraft] = useState<BookingPolicy>(bookingPolicy);
  const [policySaving, setPolicySaving] = useState(false);

  function updateDaySetting(day: string, field: keyof DaySetting, value: boolean | string) {
    setSchedule(current => {
      const currentDay = current[day] || { is_open: false, start: '09:00', end: '17:00', intervals: [{ start: '09:00', end: '17:00' }] };
      return {
        ...current,
        [day]: {
          ...currentDay,
          [field]: value,
          ...(field === 'is_open' && value === true ? {
            start: currentDay.start || '09:00',
            end: currentDay.end || '17:00',
            intervals: currentDay.intervals?.length ? currentDay.intervals : [{ start: '09:00', end: '17:00' }],
          } : {}),
        },
      };
    });
    setMessage(null);
  }

  function updateInterval(day: string, index: number, field: 'start' | 'end', value: string) {
    setSchedule(current => {
      const intervals = (current[day]?.intervals || []).map((interval, intervalIndex) =>
        intervalIndex === index ? { ...interval, [field]: value } : interval);
      return {
        ...current,
        [day]: {
          ...current[day],
          intervals,
          start: intervals[0]?.start || '09:00',
          end: intervals.at(-1)?.end || '17:00',
        },
      };
    });
    setMessage(null);
  }

  function addInterval(day: string) {
    setSchedule(current => {
      const intervals = current[day]?.intervals || [];
      const lastEnd = intervals.at(-1)?.end || '09:00';
      const [hour, minute] = lastEnd.split(':').map(Number);
      const nextStart = `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
      const nextEndHour = Math.min(hour + 1, 23);
      const nextEnd = `${String(nextEndHour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
      const nextIntervals = [...intervals, { start: nextStart, end: nextEnd }];
      return { ...current, [day]: { ...current[day], intervals: nextIntervals, start: nextIntervals[0]?.start || '09:00', end: nextIntervals.at(-1)?.end || '17:00' } };
    });
    setMessage(null);
  }

  function removeInterval(day: string, index: number) {
    setSchedule(current => {
      const intervals = (current[day]?.intervals || []).filter((_, intervalIndex) => intervalIndex !== index);
      return {
        ...current,
        [day]: {
          ...current[day],
          intervals,
          is_open: intervals.length > 0,
          start: intervals[0]?.start || '09:00',
          end: intervals.at(-1)?.end || '17:00',
        },
      };
    });
    setMessage(null);
  }

  function intervalError(dayConfig: DaySetting) {
    const intervals = dayConfig.intervals || [];
    if (!dayConfig.is_open) return '';
    if (intervals.length === 0) return 'נדרש לפחות טווח פעילות אחד.';
    for (let index = 0; index < intervals.length; index += 1) {
      const interval = intervals[index];
      if (!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(interval.start) || !/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(interval.end)) return `טווח ${index + 1}: יש להזין שעה תקינה.`;
      if (interval.start >= interval.end) return `טווח ${index + 1}: שעת הפתיחה חייבת להיות לפני שעת הסגירה.`;
      if (index > 0 && interval.start < intervals[index - 1].end) return `טווח ${index + 1}: חופף לטווח הקודם או אינו מסודר לפי סדר זמנים.`;
    }
    return '';
  }

  async function saveException(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!saveAvailabilityException || !exceptionStart) return;
    if ((exceptionKind === 'blocked_hours' || exceptionKind === 'availability_exception') && (!exceptionTimeStart || !exceptionTimeEnd || exceptionTimeStart >= exceptionTimeEnd)) {
      setMessage({ error:true, text:'יש לבחור טווח שעות תקין.' });
      return;
    }
    if (exceptionEnd && exceptionStart && exceptionEnd < exceptionStart) {
      setMessage({ error:true, text:'תאריך הסיום חייב להיות אחרי תאריך ההתחלה.' });
      return;
    }
    setExceptionSaving(true);
    setMessage(null);
    try {
      await saveAvailabilityException({ kind:exceptionKind, starts_on:exceptionStart, ends_on:exceptionEnd || exceptionStart, start_time:(exceptionKind === 'blocked_hours' || exceptionKind === 'availability_exception') ? exceptionTimeStart : null, end_time:(exceptionKind === 'blocked_hours' || exceptionKind === 'availability_exception') ? exceptionTimeEnd : null, note:exceptionNote.trim() || null });
      setExceptionStart(''); setExceptionEnd(''); setExceptionNote('');
      setMessage({ error:false, text:'חריג הזמינות נשמר.' });
    } catch {
      setMessage({ error:true, text:'לא ניתן לשמור חריג זמינות עד שהמיגרציה החדשה תהיה זמינה.' });
    } finally { setExceptionSaving(false); }
  }

  async function savePolicy(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!saveBookingPolicy) return;
    setPolicySaving(true);
    try {
      await saveBookingPolicy(policyDraft);
      setMessage({ error:false, text:'מדיניות ההזמנה נשמרה.' });
    } catch {
      setMessage({ error:true, text:'לא ניתן לשמור את מדיניות ההזמנה.' });
    } finally { setPolicySaving(false); }
  }

  async function handleSaveSettings(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving || invalidSchedule || !isValidWeeklyHours(schedule)) {
      setMessage({ error: true, text: 'שעות הפעילות אינן תקינות. בדקו את השעות ונסו שוב.' });
      return;
    }

    setSaving(true);
    setMessage(null);
    try {
      await saveWeeklyHours(schedule);
      setMessage({ error: false, text: 'שעות הפעילות נשמרו.' });
    } catch {
      setMessage({ error: true, text: 'לא ניתן לשמור את שעות הפעילות. בדקו את ההתחברות והרשאות העסק ונסו שוב.' });
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="space-y-6 max-w-xl mx-auto text-right" dir="rtl">
      <div className="bg-white rounded-[2rem] shadow-xl p-6 border border-neutral-200/60">
        <h2 className="text-lg font-bold text-neutral-900 mb-1">🗓️ הגדרת שעות פעילות שבועיות</h2>
        <p className="text-neutral-400 text-xs mb-5">הגדר שעות פתיחה וסגירה מותאמות אישית לכל יום בשבוע בנפרד.</p>
        <form onSubmit={handleSaveSettings} className="space-y-3">
          <fieldset disabled={saving} className="space-y-3">
            <legend className="sr-only">שעות פעילות לכל יום בשבוע</legend>
          {DAYS_NAMES.map((dayName, index) => {
            const dayKey = index.toString();
            const dayConfig = schedule[dayKey] || { is_open: false, start: '09:00', end: '17:00' };
            return (
              <div key={index} className="flex flex-col sm:flex-row items-start sm:items-center justify-between p-4 bg-neutral-50 rounded-2xl border border-neutral-100 gap-3">
                <label className="flex items-center gap-3 cursor-pointer min-w-[100px]">
                  <input type="checkbox" checked={dayConfig.is_open} onChange={(e) => updateDaySetting(dayKey, 'is_open', e.target.checked)} className="w-4 h-4 accent-neutral-900 rounded" />
                  <span className={`text-sm font-bold ${dayConfig.is_open ? 'text-neutral-900' : 'text-neutral-400 line-through'}`}>{dayName}</span>
                </label>
                {dayConfig.is_open ? (
                  <div className="flex flex-col items-end gap-2 text-xs font-semibold w-full sm:w-auto">
                    {(dayConfig.intervals || [{ start: dayConfig.start, end: dayConfig.end }]).map((interval, intervalIndex) => (
                      <div key={intervalIndex} className="flex items-center gap-2">
                        <span className="text-neutral-400">{intervalIndex + 1}</span>
                        <label className="flex items-center gap-1"><span>מ-:</span><input type="time" step="60" aria-label={intervalIndex === 0 ? `${dayName}: שעת פתיחה` : `${dayName}: שעת פתיחה ${intervalIndex + 1}`} value={interval.start} onChange={(e) => updateInterval(dayKey, intervalIndex, 'start', e.target.value)} className="min-w-0 border rounded-xl p-2 bg-white" /></label>
                        <label className="flex items-center gap-1"><span>עד:</span><input type="time" step="60" aria-label={intervalIndex === 0 ? `${dayName}: שעת סגירה` : `${dayName}: שעת סגירה ${intervalIndex + 1}`} value={interval.end} onChange={(e) => updateInterval(dayKey, intervalIndex, 'end', e.target.value)} className="min-w-0 border rounded-xl p-2 bg-white" /></label>
                        <button type="button" aria-label={`${dayName}: מחיקת טווח ${intervalIndex + 1}`} onClick={() => removeInterval(dayKey, intervalIndex)} className="rounded-lg border border-red-200 px-2 py-2 text-red-700">מחק</button>
                      </div>
                    ))}
                    <button type="button" onClick={() => addInterval(dayKey)} className="rounded-lg border border-neutral-300 px-3 py-2 text-neutral-700">הוספת טווח</button>
                    {intervalError(dayConfig) && <p role="alert" className="w-full text-right text-xs font-semibold text-red-700">{intervalError(dayConfig)}</p>}
                  </div>
                ) : <span className="text-[0.625rem] text-neutral-400 font-bold bg-neutral-200/50 px-2.5 py-1 rounded-md">🔒 סגור קבוע</span>}
              </div>
            );
          })}
          </fieldset>
          {invalidSchedule && <p role="alert" className="text-sm text-red-700">הגדרת שעות הפעילות הקיימת אינה תקינה. לא ניתן לשנות אותה אוטומטית; יש לפנות לתמיכה.</p>}
          <button type="submit" disabled={saving || invalidSchedule} className="w-full bg-neutral-900 text-white font-bold py-3.5 rounded-2xl text-xs tracking-widest mt-4 uppercase shadow-lg disabled:opacity-60">{saving ? 'שומר שינויים...' : 'שמור שעות פעילות'}</button>
          {message && <p role={message.error ? 'alert' : 'status'} className={`text-sm ${message.error ? 'text-red-700' : 'text-green-800'}`}>{message.text}</p>}
        </form>
      </div>

      <div className="bg-white rounded-[2rem] shadow-xl p-6 border border-neutral-200/60">
        <h2 className="text-lg font-bold text-neutral-900 mb-1">חריגי זמינות</h2>
        <p className="text-neutral-400 text-xs mb-5">הפסקה חד־פעמית, יום מלא סגור או טווח חופשה.</p>
        <form onSubmit={saveException} className="grid gap-3 sm:grid-cols-2">
          <label className="grid gap-1 text-xs font-semibold">סוג חריג<select value={exceptionKind} onChange={(event) => setExceptionKind(event.target.value)} className="min-h-11 rounded-xl border px-3 py-2"><option value="closed_day">יום מלא סגור</option><option value="vacation">חופשה / כמה ימים</option><option value="holiday">חג</option><option value="blocked_hours">שעות חסומות</option><option value="availability_exception">חריג שעות</option></select></label>
          <label className="grid gap-1 text-xs font-semibold">תאריך התחלה<input type="date" required value={exceptionStart} onChange={(event) => setExceptionStart(event.target.value)} className="min-h-11 rounded-xl border px-3 py-2" /></label>
          {exceptionKind !== 'closed_day' && exceptionKind !== 'holiday' && <label className="grid gap-1 text-xs font-semibold">תאריך סיום<input type="date" value={exceptionEnd} onChange={(event) => setExceptionEnd(event.target.value)} className="min-h-11 rounded-xl border px-3 py-2" /></label>}
          {(exceptionKind === 'blocked_hours' || exceptionKind === 'availability_exception') && <><label className="grid gap-1 text-xs font-semibold">התחלה<input type="time" value={exceptionTimeStart} onChange={(event) => setExceptionTimeStart(event.target.value)} className="min-h-11 rounded-xl border px-3 py-2" /></label><label className="grid gap-1 text-xs font-semibold">סיום<input type="time" value={exceptionTimeEnd} onChange={(event) => setExceptionTimeEnd(event.target.value)} className="min-h-11 rounded-xl border px-3 py-2" /></label></>}
          <label className="grid gap-1 text-xs font-semibold sm:col-span-2">הערה פנימית<input value={exceptionNote} onChange={(event) => setExceptionNote(event.target.value)} maxLength={500} className="min-h-11 rounded-xl border px-3 py-2" /></label>
          <button type="submit" disabled={exceptionSaving} className="sm:col-span-2 min-h-11 rounded-xl bg-neutral-900 px-4 py-3 text-xs font-bold text-white disabled:opacity-50">{exceptionSaving ? 'שומר...' : 'שמירת חריג זמינות'}</button>
        </form>
        {availabilityExceptions.length > 0 && <div className="mt-5 space-y-2">{availabilityExceptions.map((exception) => <div key={exception.id} className="flex items-center justify-between gap-3 rounded-xl border p-3 text-xs"><div><strong>{exception.kind}</strong><p className="mt-1 text-neutral-500">{exception.starts_on}{exception.ends_on && exception.ends_on !== exception.starts_on ? ` — ${exception.ends_on}` : ''}{exception.start_time ? ` · ${exception.start_time}-${exception.end_time}` : ''}</p></div>{exception.id && deleteAvailabilityException && <button type="button" onClick={() => void deleteAvailabilityException(exception.id as string)} className="rounded-lg border border-red-200 px-3 py-2 text-red-700">מחיקה</button>}</div>)}</div>}
      </div>

      <div className="bg-white rounded-[2rem] shadow-xl p-6 border border-neutral-200/60">
        <h2 className="text-lg font-bold text-neutral-900 mb-1">מדיניות הזמנה</h2>
        <form onSubmit={savePolicy} className="mt-4 grid gap-3 sm:grid-cols-2">
          <label className="grid gap-1 text-xs font-semibold">זמן התראה מינימלי להזמנת תור<input type="number" min="0" max="10080" value={policyDraft.leadTimeMinutes} onChange={(event) => setPolicyDraft((current) => ({ ...current, leadTimeMinutes:Number(event.target.value) }))} className="min-h-11 rounded-xl border px-3 py-2" /><span className="text-[11px] font-normal leading-5 text-neutral-500">כמה זמן מראש לקוחות יכולים להזמין. לדוגמה: 120 דקות אומרת שאי אפשר להזמין תור בעוד פחות משעתיים.</span></label>
          <label className="grid gap-1 text-xs font-semibold">חלון הזמנה מראש בימים<input type="number" min="1" max="365" value={policyDraft.advanceBookingDays} onChange={(event) => setPolicyDraft((current) => ({ ...current, advanceBookingDays:Number(event.target.value) }))} className="min-h-11 rounded-xl border px-3 py-2" /></label>
          <label className="grid gap-1 text-xs font-semibold">זמן הפסקה בין תורים<input type="number" min="0" max="240" value={policyDraft.bufferMinutes} onChange={(event) => setPolicyDraft((current) => ({ ...current, bufferMinutes:Number(event.target.value) }))} className="min-h-11 rounded-xl border px-3 py-2" /><span className="text-[11px] font-normal leading-5 text-neutral-500">זמן הכנה או ניקיון שמוזמן ביניהם. לדוגמה: 15 דקות משאיר רווח בין סוף תור לתחילת התור הבא.</span></label>
          <label className="grid gap-1 text-xs font-semibold">הודעה לשינוי מועד בשעות<input type="number" min="0" max="720" value={policyDraft.rescheduleNoticeHours} onChange={(event) => setPolicyDraft((current) => ({ ...current, rescheduleNoticeHours:Number(event.target.value) }))} className="min-h-11 rounded-xl border px-3 py-2" /></label>
          <button type="submit" disabled={policySaving} className="sm:col-span-2 min-h-11 rounded-xl bg-neutral-900 px-4 py-3 text-xs font-bold text-white disabled:opacity-50">{policySaving ? 'שומר...' : 'שמירת מדיניות ההזמנה'}</button>
        </form>
      </div>
    </div>
  );
}
