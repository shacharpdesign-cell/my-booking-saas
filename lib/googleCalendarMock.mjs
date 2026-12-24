export function createMockGoogleOAuth({ state, redirectUri='http://127.0.0.1:3188/panel' }={}) {
  const safeState=String(state||'').trim();
  if(!safeState) throw new Error('OAUTH_STATE_REQUIRED');
  return { authorizationUrl:`https://accounts.mock.google.test/oauth?state=${encodeURIComponent(safeState)}&redirect_uri=${encodeURIComponent(redirectUri)}&mode=simulation`, state:safeState, simulated:true };
}

export function exchangeMockGoogleCode(code) {
  if(!code) throw new Error('OAUTH_CODE_REQUIRED');
  return { accessToken:`mock-access:${code.slice(0,8)}`, refreshToken:`mock-refresh:${code.slice(0,8)}`, expiresAt:new Date(Date.now()+3600000).toISOString(), encryptedStorageOnly:true, simulated:true };
}

export function listMockGoogleCalendars() {
  return [{id:'mock-primary',name:'יומן עסקי ראשי',primary:true,timeZone:'Asia/Jerusalem'},{id:'mock-private',name:'לוח אישי',primary:false,timeZone:'Asia/Jerusalem'}];
}

export function createMockCalendarEvent({ appointmentId,title,start,end,businessAddress='',calendarId='mock-primary' }) {
  if(!appointmentId||!title||!start||!end) throw new Error('EVENT_REQUIRED');
  return { id:`mock-event:${appointmentId}`, calendarId, appointmentId, title, start, end, address:businessAddress, ownership:'internal', synchronized:false, simulated:true };
}

export function reconcileMockBusyPeriods(events=[], dateKey) {
  return (events||[]).filter(event=>event.dateKey===dateKey&&event.status==='busy').map(event=>({start:event.start,end:event.end,source:'google',privacySafe:true,blocksMyBooking:true}));
}
