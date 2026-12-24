import { NextResponse } from 'next/server';
import { createGoogleOAuthState, validateGoogleOAuthState } from '../../../lib/googleCalendarProvider.mjs';

export async function GET(request) {
  const url=new URL(request.url);
  const action=url.searchParams.get('action')||'start';
  if(action==='start'){
    const profileId=url.searchParams.get('profileId');
    if(!profileId)return NextResponse.json({error:'PROFILE_REQUIRED'},{status:400});
    const state=createGoogleOAuthState(profileId);
    return NextResponse.json({simulated:true,authorizationUrl:`https://accounts.mock.google.test/oauth?state=${encodeURIComponent(state)}&mode=simulation`,state});
  }
  if(action==='callback'){
    const profileId=url.searchParams.get('profileId'); const state=url.searchParams.get('state');
    if(!validateGoogleOAuthState(state,profileId))return NextResponse.json({error:'INVALID_OAUTH_STATE'},{status:400});
    return NextResponse.json({simulated:true,status:'mock_authorized',calendarId:'mock-primary'});
  }
  if(action==='disconnect')return NextResponse.json({simulated:true,status:'not_connected'});
  return NextResponse.json({error:'UNKNOWN_ACTION'},{status:400});
}
