import crypto from 'node:crypto';

export function encryptGoogleToken(plaintext, keyHex) {
  if(!plaintext) throw new Error('TOKEN_REQUIRED');
  if(!keyHex||keyHex.length<64) throw new Error('ENCRYPTION_KEY_REQUIRED');
  const key=Buffer.from(keyHex.slice(0,64),'hex');
  const iv=crypto.randomBytes(12);
  const cipher=crypto.createCipheriv('aes-256-gcm',key,iv);
  const encrypted=Buffer.concat([cipher.update(String(plaintext),'utf8'),cipher.final()]);
  return {ciphertext:Buffer.concat([iv,cipher.getAuthTag(),encrypted]).toString('base64'),keyId:'google-calendar-v1'};
}

export function decryptGoogleToken(ciphertext,keyHex) {
  if(!ciphertext) throw new Error('CIPHERTEXT_REQUIRED');
  if(!keyHex||keyHex.length<64) throw new Error('ENCRYPTION_KEY_REQUIRED');
  const key=Buffer.from(keyHex.slice(0,64),'hex');
  const body=Buffer.from(ciphertext,'base64');
  const iv=body.subarray(0,12); const tag=body.subarray(12,28); const encrypted=body.subarray(28);
  const decipher=crypto.createDecipheriv('aes-256-gcm',key,iv); decipher.setAuthTag(tag);
  return Buffer.concat([decipher.update(encrypted),decipher.final()]).toString('utf8');
}

export function createGoogleOAuthState(profileId) {
  if(!profileId) throw new Error('PROFILE_REQUIRED');
  const nonce=crypto.randomBytes(24).toString('base64url');
  return `${profileId}.${nonce}`;
}

export function validateGoogleOAuthState(state,profileId) {
  if(!state||!profileId) return false;
  const dot=state.indexOf('.');
  return dot>0&&state.slice(0,dot)===profileId&&state.slice(dot+1).length>=32;
}

export function normalizeGoogleEventTime(value) {
  const date=new Date(value);
  if(!Number.isFinite(date.getTime())) throw new Error('INVALID_EVENT_TIME');
  return date.toISOString();
}

export function buildConflictDecision(internalAppointment, googleBusyEvents) {
  const start=new Date(internalAppointment.start).getTime(); const end=new Date(internalAppointment.end).getTime();
  const conflict=(googleBusyEvents||[]).some(event=>start<new Date(event.end).getTime()&&end>new Date(event.start).getTime());
  return conflict?{blocked:true,reason:'EXTERNAL_GOOGLE_BUSY'}:{blocked:false,reason:null};
}
