export function calculateAnalytics({ appointments = [], customers = [], services = [], sessions = [], rangeFrom, rangeThrough, now = new Date() }) {
  const from = rangeFrom ? new Date(`${rangeFrom}T00:00:00Z`) : null;
  const through = rangeThrough ? new Date(`${rangeThrough}T23:59:59Z`) : null;
  const inRange = (instant) => {
    const date = new Date(instant);
    return (!from || date >= from) && (!through || date <= through);
  };

  const rangedAppointments = appointments.filter((appointment) => inRange(appointment.start_time));
  const completed = rangedAppointments.filter((appointment) => appointment.status === 'completed');
  const scheduled = rangedAppointments.filter((appointment) => appointment.status === 'scheduled');
  const cancelled = rangedAppointments.filter((appointment) => appointment.status === 'cancelled');
  const noShows = rangedAppointments.filter((appointment) => appointment.status === 'no_show' || appointment.status === 'noshow');

  const priceByService = new Map(services.map((service) => [service.id, Number(service.price) || 0]));
  const estimatedScheduledValue = scheduled.reduce((total, appointment) => total + (priceByService.get(appointment.service_id) || 0), 0);
  const estimatedCompletedValue = completed.reduce((total, appointment) => total + (priceByService.get(appointment.service_id) || 0), 0);

  const serviceCounts = new Map();
  rangedAppointments.forEach((appointment) => {
    if (!appointment.service_id) return;
    serviceCounts.set(appointment.service_id, (serviceCounts.get(appointment.service_id) || 0) + 1);
  });
  const popularServices = services.map((service) => ({
    id: service.id,
    name: service.name,
    count: serviceCounts.get(service.id) || 0,
    price: Number(service.price) || 0,
  })).sort((a, b) => b.count - a.count);

  const byHour = new Map();
  const byDay = new Map();
  rangedAppointments.forEach((appointment) => {
    const date = new Date(appointment.start_time);
    const hour = Number(new Intl.DateTimeFormat('en-GB', { hour: '2-digit', hour12: false, timeZone: 'Asia/Jerusalem' }).format(date));
    const day = new Intl.DateTimeFormat('en-US', { weekday: 'short', timeZone: 'Asia/Jerusalem' }).format(date);
    byHour.set(hour, (byHour.get(hour) || 0) + 1);
    byDay.set(day, (byDay.get(day) || 0) + 1);
  });

  const returningCustomers = customers.filter((customer) => Number(customer.visits || 0) > 1).length;
  const threshold = new Date(now);
  threshold.setUTCDate(threshold.getUTCDate() - 45);
  const dueCustomers = customers.filter((customer) => {
    const last = customer.lastAppointment ? new Date(customer.lastAppointment) : null;
    return Boolean(last && !Number.isNaN(last.getTime()) && last < threshold && Number(customer.completed || 0) > 0);
  }).length;

  const scheduledSessions = sessions.filter((session) => session.session_status === 'scheduled');
  const registeredSeats = scheduledSessions.reduce((total, session) => total + Number(session.occupied_seats || 0), 0);
  const remainingSeats = scheduledSessions.reduce((total, session) => total + Math.max(0, Number(session.capacity || 0) - Number(session.occupied_seats || 0)), 0);
  const fullSessions = scheduledSessions.filter((session) => Number(session.occupied_seats || 0) >= Number(session.capacity || 0)).length;
  const lowOccupancySessions = scheduledSessions.filter((session) => Number(session.capacity || 0) > 0 && Number(session.occupied_seats || 0) / Number(session.capacity) < 0.5).length;

  return {
    totalBookings: rangedAppointments.length,
    scheduled: scheduled.length,
    completed: completed.length,
    cancelled: cancelled.length,
    noShows: noShows.length,
    newCustomers: customers.filter((customer) => inRange(customer.created_at)).length,
    returningCustomers,
    dueCustomers,
    estimatedScheduledValue,
    estimatedCompletedValue,
    popularServices,
    busiestHour: Array.from(byHour.entries()).sort((a, b) => b[1] - a[1])[0] || null,
    busiestDay: Array.from(byDay.entries()).sort((a, b) => b[1] - a[1])[0] || null,
    quietestHour: Array.from(byHour.entries()).sort((a, b) => a[1] - b[1])[0] || null,
    hourlyDemand: Object.fromEntries(byHour),
    dailyDemand: Object.fromEntries(byDay),
    fitness: {
      scheduledSessions: scheduledSessions.length,
      registeredSeats,
      remainingSeats,
      fullSessions,
      lowOccupancySessions,
    },
  };
}

export function generateSmartRecommendations({ analytics, appointments = [], requests = [], sessions = [], now = new Date() }) {
  const recommendations = [];
  const nowMs = now.getTime();

  appointments.filter((appointment) => appointment.status === 'cancelled').slice(0, 20).forEach((appointment) => {
    recommendations.push({
      type: 'cancelled_slot', priority: 'high', status: 'open',
      reason: 'תור בוטל ושעותיו עשויות להיות זמינות להזמנה מחדש.',
      supportingData: { appointmentId: appointment.id, date: appointment.start_time },
      estimatedValue: Number(appointment.price || 0) || null,
      suggestedAction: 'view_calendar', expiresAt: new Date(nowMs + 72 * 60 * 60 * 1000).toISOString(),
    });
  });

  if (analytics.dueCustomers > 0) {
    recommendations.push({
      type: 'returning_customer', priority: 'medium', status: 'open',
      reason: 'קיימים לקוחות עם היסטוריית ביקורים שלא חזרו בפרק הזמן שנבחר.',
      supportingData: { customerCount: analytics.dueCustomers }, estimatedValue: null,
      suggestedAction: 'view_customers', expiresAt: new Date(nowMs + 7 * 24 * 60 * 60 * 1000).toISOString(),
    });
  }

  requests.filter((request) => request.status === 'open').slice(0, 20).forEach((request) => {
    recommendations.push({
      type: 'unmet_demand', priority: 'high', status: 'open',
      reason: 'לקוח השאיר בקשת הזמנה שלא מולאה.',
      supportingData: { requestId: request.request_id, serviceId: request.service_id },
      estimatedValue: null, suggestedAction: 'prepare_message',
      expiresAt: request.expires_at,
    });
  });

  if (analytics.fitness.fullSessions > 0) recommendations.push({
    type: 'fully_booked_class', priority: 'medium', status: 'open',
    reason: 'קיימים שיעורים מלאים שעשויים ליצור ביקוש לשיעורים חלופיים.',
    supportingData: { fullSessions: analytics.fitness.fullSessions }, estimatedValue: null,
    suggestedAction: 'open_class', expiresAt: new Date(nowMs + 72 * 60 * 60 * 1000).toISOString(),
  });

  if (analytics.fitness.lowOccupancySessions > 0) recommendations.push({
    type: 'low_occupancy_class', priority: 'medium', status: 'open',
    reason: 'קיימים שיעורי קבוצות עם תפוסה נמוכה מ־50%.',
    supportingData: { lowOccupancySessions: analytics.fitness.lowOccupancySessions }, estimatedValue: null,
    suggestedAction: 'open_class', expiresAt: new Date(nowMs + 72 * 60 * 60 * 1000).toISOString(),
  });

  sessions.filter((session) => Number(session.capacity || 0) - Number(session.occupied_seats || 0) > 0).slice(0, 20).forEach((session) => {
    recommendations.push({
      type: 'available_class_capacity', priority: 'medium', status: 'open',
      reason: 'נשארו מקומות בשיעור קבוצתי.',
      supportingData: { sessionId: session.session_id, remaining: Number(session.capacity || 0) - Number(session.occupied_seats || 0) },
      estimatedValue: null, suggestedAction: 'open_participants',
      expiresAt: session.start_time,
    });
  });

  const byType = new Map();
  recommendations.forEach((recommendation) => {
    const key = `${recommendation.type}:${recommendation.supportingData.appointmentId || recommendation.supportingData.requestId || recommendation.supportingData.sessionId || ''}`;
    if (!byType.has(key)) byType.set(key, recommendation);
  });
  const priority = { high: 3, medium: 2, low: 1 };
  return Array.from(byType.values()).sort((a, b) => priority[b.priority] - priority[a.priority]);
}
