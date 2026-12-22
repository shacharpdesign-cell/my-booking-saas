import test from 'node:test';
import assert from 'node:assert/strict';
import { applyJobRetry, cancellationInvalidatesJobs, claimDueJobs, rescheduleInvalidatesJobs, scheduleAppointmentReminders, SimulatedWhatsAppProvider } from './notificationAutomation.mjs';

test('appointment reminders are scheduled in Jerusalem-aware ISO timestamps', () => {
  const jobs = scheduleAppointmentReminders({ appointmentStart:'2026-07-20T07:00:00+03:00', now:new Date('2026-07-19T06:00:00+03:00'), settings:{confirmationEnabled:true,attendanceConfirmationEnabled:true,attendanceReminderHours:24,reminderEnabled:true,additionalReminderHours:2} });
  assert.equal(jobs.length, 3);
  assert.equal(jobs[1].scheduledAt, '2026-07-19T04:00:00.000Z');
  assert.equal(jobs[2].scheduledAt, '2026-07-20T02:00:00.000Z');
  assert.equal(jobs.every(job=>job.timezone==='Asia/Jerusalem'), true);
});

test('cancellation and reschedule invalidate pending reminder jobs but not completed delivery', () => {
  const jobs=[{eventIdentity:'appointment-1',status:'scheduled'},{eventIdentity:'appointment-1',status:'delivered'},{eventIdentity:'appointment-2',status:'failed'}];
  assert.deepEqual(cancellationInvalidatesJobs('appointment-1',jobs).map(job=>job.status),['cancelled','delivered','failed']);
  assert.deepEqual(rescheduleInvalidatesJobs('appointment-2',jobs).map(job=>job.status),['scheduled','delivered','cancelled']);
});

test('due jobs claim atomically and stale retry uses bounded backoff', () => {
  const now=new Date('2026-01-01T00:00:00Z');
  const jobs=[{deduplicationKey:'a',status:'scheduled',scheduledAt:'2025-12-31T23:00:00Z'}];
  const claim=claimDueJobs(jobs,{now,limit:1});
  assert.equal(claim.claimed.length,1);
  assert.equal(claim.claimed[0].status,'processing');
  const retry=applyJobRetry({attemptCount:0},now,5);
  assert.equal(retry.status,'failed');
  assert.equal(retry.nextAttemptAt,'2026-01-01T00:00:30.000Z');
});

test('simulated WhatsApp provider distinguishes success and failure', async () => {
  const success=await new SimulatedWhatsAppProvider().dispatch({deduplicationKey:'job-1'},1);
  assert.equal(success.state,'simulated');
  const failure=await new SimulatedWhatsAppProvider({failOnAttempt:1}).dispatch({deduplicationKey:'job-2'},1);
  assert.equal(failure.state,'failed');
  assert.equal(failure.retryable,true);
});
