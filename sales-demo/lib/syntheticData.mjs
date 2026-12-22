const FIRST_NAMES = ['נועה','מאיה','תמר','עדי','ליה','שירה','אלה','רותם','יעל','טל','אביגיל','ליאור','מיכל','דניאל','אורי','עומר','איתי','רון','יונתן','גל','אלון','יהונתן','גיא','אסף','יוסף','משה','אלירן','הילה','רונית','מירב','שני','סיגל','גלית','עינב','חן','מור','אפרת','דנה','עדן','שי','ניר','ליבי','עמית','יערה','שקד','שלי','קרן','ליאת','נעמה','הדר','אייל','דור','תומר','סער','אריאל','איתי','קובי','יואב','איתמר'];
const LAST_NAMES = ['כהן','לוי','מזרחי','פרץ','אביעד','שחר','ברק','חדד','אברהם','שלום','דויד','גולן','ביטון','גרין','מלכי','רוזן','אשכנזי','בן דוד','כץ','אלון','מור','שפירא','פישר','סבן','אלבז','נסים','עזרא','זוהר','ארז','קורן','עוז','הררי','חן','נבון','רום','עמית'];

export function seededRandom(seed) {
  let value = seed >>> 0;
  return () => {
    value = (value * 1664525 + 1013904223) >>> 0;
    return value / 4294967296;
  };
}

function hashText(text) {
  let hash = 2166136261;
  for (const char of text) hash = Math.imul(hash ^ char.charCodeAt(0), 16777619);
  return hash >>> 0;
}

function dateKeyOffset(base, offset) {
  const date = new Date(`${base}T12:00:00Z`);
  date.setUTCDate(date.getUTCDate() + offset);
  return date.toISOString().slice(0, 10);
}

function displayDate(dateKey) {
  return new Intl.DateTimeFormat('he-IL', { day:'numeric', month:'short', timeZone:'UTC' }).format(new Date(`${dateKey}T12:00:00Z`));
}

const INDUSTRY_CONFIG = {
  barber:{ customerCount:180, monthlyAppointments:240, names:['ספרות אור','Barber & Tone','אורלאן'] },
  beauty:{ customerCount:120, monthlyAppointments:150, names:['Pearl & Bloom','Beauty Lab'] },
  wellness:{ customerCount:95, monthlyAppointments:110, names:['Sage & Root','מרחב תנועה'] },
  fit:{ customerCount:150, monthlyAppointments:420, names:['Forma Training','Power Studio'] },
};

export function createSyntheticBusinessData(business, now = new Date()) {
  const template = business.template || (business.type === 'trainer' ? 'fit' : business.type);
  const config = INDUSTRY_CONFIG[template] || INDUSTRY_CONFIG.barber;
  const random = seededRandom(hashText(`${business.id}-${template}-2026`));
  const base = now.toISOString().slice(0, 10);
  const monthTarget = config.monthlyAppointments;
  const customers = Array.from({ length:config.customerCount }, (_, index) => {
    const first = FIRST_NAMES[(index * 7 + Math.floor(random() * 5)) % FIRST_NAMES.length];
    const last = LAST_NAMES[(index * 11 + Math.floor(random() * 4)) % LAST_NAMES.length];
    const daysSinceVisit = index % 17 === 0 ? 45 + Math.floor(random() * 75) : 3 + Math.floor(random() * 38);
    return {
      id:`${template}-customer-${index + 1}`,
      name:`${first} ${last}`,
      visits:2 + Math.floor(random() * (template === 'fit' ? 18 : 10)),
      lastVisitOffset:-daysSinceVisit,
      waitlistOptIn:index % 19 === 0,
      segment:index % 17 === 0 ? 'חזרות נמוכות' : index % 8 === 0 ? 'לקוח חוזר' : 'לקוח פעיל',
      maskedPhone:`050-***-${String(1000 + index).slice(-4)}`,
    };
  });

  const services = Array.isArray(business.services) && business.services.length
    ? business.services
    : [{ id:`${template}-service`, name:template === 'fit' ? 'שיעור קבוצתי' : 'שירות', duration:template === 'fit' ? 45 : 60, price:200 }];
  const appointments = [];
  const sixMonthsDays = 182;
  const dailyCount = template === 'fit' ? Math.ceil(monthTarget / 30) : Math.ceil(monthTarget / 30);

  for (let offset = -sixMonthsDays; offset < 62; offset += 1) {
    const dateKey = dateKeyOffset(base, offset);
    const date = new Date(`${dateKey}T12:00:00Z`);
    const weekday = date.getUTCDay();
    if (weekday === 6) continue;
    const weekdayFactor = weekday === 1 || weekday === 5 ? 0.72 : weekday === 3 || weekday === 4 ? 1.25 : 1;
    const count = Math.max(1, Math.round(dailyCount * weekdayFactor));
    for (let index = 0; index < count; index += 1) {
      const customer = customers[Math.floor(random() * customers.length)];
      const service = services[Math.floor(random() * services.length)];
      const hour = 9 + ((index * 2 + Math.floor(random() * 3)) % 8);
      const minute = random() > 0.5 ? 30 : 0;
      const startMinutes = hour * 60 + minute;
      const endMinutes = startMinutes + Number(service.duration || 60);
      const roll = random();
      let status = 'scheduled';
      let attendance = 'not_requested';
      if (offset < -7) {
        status = roll < 0.82 ? 'completed' : roll < 0.93 ? 'cancelled' : 'no_show';
        attendance = status === 'completed' ? (random() > 0.15 ? 'confirmed' : 'pending') : status === 'no_show' ? 'no_show' : 'not_requested';
      } else if (offset < 0) {
        status = roll < 0.78 ? 'completed' : roll < 0.9 ? 'cancelled' : 'no_show';
        attendance = status === 'completed' ? 'confirmed' : status === 'no_show' ? 'no_show' : 'not_requested';
      } else if (roll < 0.08) {
        status = 'rescheduled';
      }
      appointments.push({
        id:`${template}-${base}-${offset}-${index}`,
        customerId:customer.id,
        customerName:customer.name,
        maskedPhone:customer.maskedPhone,
        serviceId:service.id,
        serviceName:service.name,
        duration:Number(service.duration || 60),
        price:Number(service.price || 0),
        date:dateKey,
        time:`${String(hour).padStart(2,'0')}:${String(minute).padStart(2,'0')}`,
        startMinutes,
        endMinutes,
        status,
        attendance,
        industry:template,
        demoBusinessId:business.id,
        waitlistOffer:customer.waitlistOptIn && offset > 0 && index % 5 === 0,
      });
    }
  }

  const notificationTypes = template === 'fit'
    ? ['new_booking','fitness','cancellation','smart_growth','waitlist','reschedule','fitness']
    : ['new_booking','attendance_pending','cancellation','smart_growth','waitlist','reschedule','informational'];
  const notificationTitles = {
    new_booking:'תור חדש נקבע', attendance_pending:'ממתין לאישור נוכחות', cancellation:'תור בוטל', smart_growth:'הזדמנות Smart Growth', waitlist:'לקוח הצטרף לרשימת המתנה', reschedule:'התור נדחה מועד', fitness:'אירוע בשיעור קבוצתי', informational:'עדכון עסקי',
  };
  const notifications = Array.from({ length:14 }, (_, index) => {
    const type = notificationTypes[index % notificationTypes.length];
    const customer = customers[(index * 3) % customers.length];
    const date = dateKeyOffset(base, -index);
    const attention = index < 5;
    return {
      id:`${template}-notification-${index + 1}`,
      type,
      title:notificationTitles[type],
      detail:customer.name,
      customerName:customer.name,
      recordId:(type==='cancellation'?appointments.find((item)=>item.status==='cancelled')?.id:null)
        || (['new_booking','attendance_pending','reschedule'].includes(type)?appointments.find((item)=>['scheduled','rescheduled'].includes(item.status))?.id:null)
        || (type==='fitness'?null:null),
      date,
      createdAt:`${date}T${String(9 + (index % 8)).padStart(2,'0')}:${String((index * 15) % 60).padStart(2,'0')}:00Z`,
      read:index > 7,
      actionStatus:attention ? 'open' : 'resolved',
      priority:index % 5 === 0 ? 'high' : index % 3 === 0 ? 'medium' : 'normal',
      businessId:business.id,
      industry:template,
    };
  });

  const waitlistCustomers = customers.filter((customer) => customer.waitlistOptIn).slice(0, 18).map((customer, index) => ({
    ...customer,
    optedInAt:dateKeyOffset(base, -(8 + index)),
    preferredService:services[index % services.length].name,
    opportunity:template === 'fit' ? 'מקום בשיעור קבוצתי' : 'שעה שהתפנתה השבוע',
  }));

  const fitSessions = template === 'fit'
    ? [
        { id:'fit-1', time:'07:30', capacity:8, occupied:8, serviceId:'fit-session-1', name:'Power Reformer', waitlist:[customers[4].name, customers[5].name], participants:customers.slice(0,8).map((customer) => customer.name), cancelled:[] },
        { id:'fit-2', time:'12:00', capacity:6, occupied:6, serviceId:'fit-session-2', name:'Strength 45', waitlist:[customers[12].name], participants:customers.slice(8,14).map((customer) => customer.name), cancelled:[customers[14].name] },
        { id:'fit-3', time:'18:30', capacity:12, occupied:7, serviceId:'fit-session-3', name:'Run & Mobility', waitlist:[customers[19].name, customers[20].name], participants:customers.slice(15,22).map((customer) => customer.name), cancelled:[customers[22].name] },
        { id:'fit-4', time:'20:00', capacity:10, occupied:4, serviceId:'fit-session-1', name:'Power Reformer', waitlist:[], participants:customers.slice(23,27).map((customer) => customer.name), cancelled:[] },
      ]
    : [];

  const recommendations = [
    { id:`${template}-growth-1`, type:'waitlist', title:'מילוי מקום שהתפנה', detail:`${waitlistCustomers[0]?.name || 'לקוח'} הצטרף לרשימת המתנה`, status:'open', customerId:waitlistCustomers[0]?.id },
    { id:`${template}-growth-2`, type:'retention', title:'לקוח עבר זמן רב', detail:`${customers[config.customerCount - 4].name} לא חזר לאחרונה`, status:'open', customerId:customers[config.customerCount - 4].id },
    { id:`${template}-growth-3`, type:'occupancy', title:'שיפור תפוסה בימים חלשים', detail:'שלבי בוקר בימים ראשון ושישי', status:'actioned', actionHistory:['נוצרה המלצה','נבחרה פעולה קלה'] },
  ];

  return {
    version:1,
    seed:hashText(`${business.id}-v1`),
    baseDate:base,
    customerCount:customers.length,
    customers,
    appointments,
    fitSessions,
    waitlistCustomers,
    notifications,
    recommendations,
    actionHistory:['הדמו נטען עם פעילות היסטורית','נוצרו המלצות Smart Growth','נבדקה רשימת המתנה'],
  };
}

export function enrichSeedBusinesses(businesses, now = new Date()) {
  return businesses.map((business) => {
    const syntheticData = createSyntheticBusinessData(business, now);
    return {
      ...business,
      syntheticData,
      ...(syntheticData.fitSessions.length ? { fitSessions:syntheticData.fitSessions } : {}),
    };
  });
}

export function appendSyntheticNotification(business, event) {
  if (!business?.syntheticData || !event?.id) return business;
  const notifications = Array.isArray(business.syntheticData.notifications) ? business.syntheticData.notifications : [];
  if (notifications.some((item) => item.id === event.id)) return business;
  return {
    ...business,
    syntheticData:{
      ...business.syntheticData,
      notifications:[{
        read:false,
        actionStatus:'open',
        priority:'normal',
        date:event.createdAt?.slice(0,10) || business.syntheticData.baseDate,
        businessId:business.id,
        industry:business.template || business.type,
        ...event,
      },...notifications],
    },
  };
}

export function calculateSyntheticMetrics(business) {
  const data = business.syntheticData;
  if (!data) return null;
  const completed = data.appointments.filter((item) => item.status === 'completed');
  const upcoming = data.appointments.filter((item) => ['scheduled','rescheduled'].includes(item.status) && item.date >= data.baseDate);
  const cancelled = data.appointments.filter((item) => item.status === 'cancelled');
  const noShows = data.appointments.filter((item) => item.status === 'no_show');
  const confirmed = data.appointments.filter((item) => item.attendance === 'confirmed').length;
  const estimatedRevenue = completed.reduce((sum, item) => sum + item.price, 0);
  const monthlyRevenue = Math.round(estimatedRevenue / 6);

  const weekdayOccupancy = Array.from({ length:7 }, (_, weekday) => {
    const matching = data.appointments.filter((item) => {
      const date = new Date(`${item.date}T12:00:00Z`);
      return date.getUTCDay() === weekday && ['completed','scheduled','rescheduled','no_show'].includes(item.status);
    });
    return { weekday, count:matching.length, appointments:matching };
  });

  const customerFrequency = data.customers.map((customer) => ({
    ...customer,
    appointments:data.appointments.filter((item) => item.customerId === customer.id).length,
  })).sort((a,b) => b.appointments - a.appointments);

  return {
    customerCount:data.customers.length,
    completedCount:completed.length,
    upcomingCount:upcoming.length,
    cancelledCount:cancelled.length,
    noShowCount:noShows.length,
    confirmedCount:confirmed,
    estimatedRevenue,
    monthlyRevenue,
    weekdayOccupancy,
    customerFrequency,
    waitlistCount:data.waitlistCustomers.length,
    unreadNotifications:data.notifications.filter((item) => !item.read).length,
    openRecommendations:data.recommendations.filter((item) => item.status === 'open').length,
  };
}

export function formatSyntheticDate(dateKey) {
  return displayDate(dateKey);
}
