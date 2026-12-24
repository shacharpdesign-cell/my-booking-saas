import { NextResponse } from 'next/server';
import { buildConflictDecision } from '../../../../lib/googleCalendarProvider.mjs';

export async function POST(request) {
  const body=await request.json().catch(()=>({}));
  const appointment={start:body.start,end:body.end};
  const busyEvents=body.busyEvents||[];
  const conflict=buildConflictDecision(appointment,busyEvents);
  return NextResponse.json({simulated:true,synchronized:false,lastSuccessfulSyncAt:new Date().toISOString(),conflict});
}
