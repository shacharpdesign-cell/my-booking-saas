export function rankBarberCustomer(candidate, opportunity) {
  if (!candidate || candidate.completedCount <= 0) {
    return { customerId:candidate?.customerId||null, eligible:false, score:0, weekdayScore:0, hourScore:0, serviceScore:0, intervalScore:0, nextVisitScore:0, recencyScore:0, frequencyScore:0, cancellationScore:0, noShowScore:0, waitlistScore:0, consentScore:0, explanationHebrew:'אין היסטוריית תורים מושלמת להתאמה.' };
  }

  const communicationConsent = candidate.communicationConsent === true;
  if (!communicationConsent && opportunity.requireCommunicationConsent === true) {
    return { customerId:candidate.customerId, eligible:false, score:0, weekdayScore:0, hourScore:0, serviceScore:0, intervalScore:0, nextVisitScore:0, recencyScore:0, frequencyScore:0, cancellationScore:0, noShowScore:0, waitlistScore:0, consentScore:0, explanationHebrew:'אין הסכמת תקשורת פעילה לקבלת הצעה.' };
  }

  if (candidate.existingUpcomingConflict === true) {
    return { customerId:candidate.customerId, eligible:false, score:0, weekdayScore:0, hourScore:0, serviceScore:0, intervalScore:0, nextVisitScore:0, recencyScore:0, frequencyScore:0, cancellationScore:0, noShowScore:0, waitlistScore:0, consentScore:0, explanationHebrew:'ללקוח יש תור קיים שחופף לזמן המבוקש.' };
  }

  const weekdayScore=candidate.dominantWeekday==null?5:Number(candidate.dominantWeekday)===Number(opportunity.weekday)?25:8;
  const hourDifference=candidate.dominantHour==null?null:Math.abs(Number(candidate.dominantHour)-Number(opportunity.hour));
  const hourScore=hourDifference==null?5:hourDifference<=1?20:hourDifference<=3?12:4;
  const serviceMatch=candidate.preferredServiceId!=null&&opportunity.serviceId!=null&&String(candidate.preferredServiceId)===String(opportunity.serviceId);
  const serviceScore=serviceMatch?25:candidate.serviceDiversity==null?5:candidate.serviceDiversity===1?15:9;

  let intervalScore=5;
  let nextVisitScore=3;
  if(candidate.averageIntervalDays!=null&&candidate.lastCompletedAt){
    const now=new Date(opportunity.now);
    const last=new Date(candidate.lastCompletedAt);
    const elapsedDays=(now.getTime()-last.getTime())/86400000;
    intervalScore=elapsedDays>=candidate.averageIntervalDays?15:8;
    const predictedDays=candidate.averageIntervalDays;
    const dueDifference=Math.abs(elapsedDays-predictedDays);
    nextVisitScore=dueDifference<=7?15:dueDifference<=21?10:5;
  }

  let recencyScore=3;
  if(candidate.lastCompletedAt){
    const elapsedDays=(new Date(opportunity.now).getTime()-new Date(candidate.lastCompletedAt).getTime())/86400000;
    recencyScore=elapsedDays<=30?10:elapsedDays<=90?7:4;
  }
  const frequencyScore=Math.min(15,Number(candidate.completedCount||0)*1.5);
  const cancellationCount=Number(candidate.cancelledCount||0);
  const cancellationScore=cancellationCount>0?Math.max(0,5-cancellationCount):5;
  const noShowCount=Number(candidate.noShowCount||0);
  const noShowScore=noShowCount>0?Math.max(0,5-noShowCount):5;
  const waitlistScore=candidate.waitlistConsent?5:0;
  const consentScore=communicationConsent?5:0;
  const rawScore=weekdayScore+hourScore+serviceScore+intervalScore+nextVisitScore+recencyScore+frequencyScore+cancellationScore+noShowScore+waitlistScore+consentScore;
  const score=Math.min(88,Math.round(rawScore*10)/10);

  const weekdayText=weekdayScore>=20?'יום שמותאם לדפוס התורים הקבוע שלו.':'יום שאינו בדיוק דפוס התורים הקבוע שלו.';
  const hourText=hourScore>=15?'השעה מתאימה לשעה הרגילה שלו.':'השעה אינה אחת השעות הנפוצות שלו.';
  const serviceText=serviceMatch?'השירות תואם היסטוריית שירות קודמת.':'השירות אינו שירות מועדף חד-משמעית.';
  const intervalText=candidate.averageIntervalDays!=null?`מרווח ביקורים ממוצע ${Math.round(candidate.averageIntervalDays)} ימים. `:'עדיין אין ממוצע ביקורים.';
  const waitlistText=candidate.waitlistConsent?' הוא הסכים לקבל הצעות זמינות.':' אין הסכמה לרשימת המתנה.';
  return {customerId:candidate.customerId,eligible:true,score,weekdayScore,hourScore,serviceScore,intervalScore,nextVisitScore,recencyScore,frequencyScore,cancellationScore,noShowScore,waitlistScore,consentScore,explanationHebrew:`${weekdayText} ${hourText} ${serviceText} ${intervalText}${waitlistText} הסכמת תקשורת פעילה.`};
}

export function rankBarberCustomers(candidates, opportunity) {
  return candidates
    .map(candidate=>rankBarberCustomer(candidate,opportunity))
    .filter(result=>result.eligible)
    .sort((a,b)=>b.score-a.score||Number(b.completedCount||0)-Number(a.completedCount||0)||Number(b.waitlistScore||0)-Number(a.waitlistScore||0)||String(a.customerId).localeCompare(String(b.customerId)))
    .slice(0,opportunity.limit||5);
}
