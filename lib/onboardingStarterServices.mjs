export function mergeMissingStarterServices(profileId, businessType, existingServices) {
  const existingNames = new Set((existingServices || []).map((service) => service.name));
  return createStarterServices(profileId, businessType).filter((service) => !existingNames.has(service.name));
}

export function createStarterServices(profileId, businessType) {
  if (!profileId || typeof profileId !== 'string') return [];
  const draft = (service) => ({ profile_id:profileId, is_active:false, ...service });
  if (businessType === 'trainer') {
    return [
      draft({ name:'Power Reformer', description:'שיעור כוח קבוצתי', duration_minutes:50, price:180, default_capacity:8 }),
      draft({ name:'Strength 45', description:'אימון כוח קצר', duration_minutes:45, price:140, default_capacity:8 }),
    ];
  }
  if (businessType === 'beauty') {
    return [draft({ name:'ניקוי עמוק לפנים', duration_minutes:60, price:360 }), draft({ name:'ייעוץ עור אישי', duration_minutes:30, price:180 })];
  }
  if (businessType === 'wellness') {
    return [draft({ name:'דיקור סיני', duration_minutes:60, price:280 }), draft({ name:'ייעוץ נטורופתיה', duration_minutes:45, price:300 })];
  }
  if (businessType === 'barber') {
    return [draft({ name:'תספורת ועיצוב', duration_minutes:45, price:180 }), draft({ name:'פן ועיצוב שיער', duration_minutes:45, price:220 })];
  }
  return [];
}
