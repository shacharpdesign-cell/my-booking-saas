export const BRAND_TEMPLATES = {
  barber: [
    { id:'terra', name:'TERRA', description:'חום פחם, טרקוטה, אמנות עריכה וסקירות טיפוגרפיות.', layout:'editorial', colors:{background:'#f7f1e8',surface:'#fffaf3',ink:'#3e2a22',accent:'#b85d3b',muted:'#806e62'} },
    { id:'noir', name:'NOIR', description:'שחור קלאסי, צילום מונוכרום ושליטה מינימלית.', layout:'monochrome', colors:{background:'#181816',surface:'#262624',ink:'#ffffff',accent:'#d5b887',muted:'#bdbdb5'} },
    { id:'lavender', name:'LAVENDER', description:'סגול בהיר, פלום עמוק ופינות מודרניות.', layout:'rounded', colors:{background:'#f4eff8',surface:'#fffaff',ink:'#3f2846',accent:'#70445f',muted:'#7e6c82'} },
  ],
  beauty: [
    { id:'luxury', name:'LUXURY', description:'שמפניה, זהב חם וטיפולים מוצגים בבוטיק.', layout:'boutique', colors:{background:'#fbf7ef',surface:'#fffdf8',ink:'#442f38',accent:'#a57c45',muted:'#806f73'} },
    { id:'soft', name:'SOFT', description:'ורוד עדין, לבן, רכיבים מעוגלים וצבעים רכים.', layout:'soft', colors:{background:'#fff6f7',surface:'#ffffff',ink:'#4b2e38',accent:'#a95f78',muted:'#80666e'} },
    { id:'natural', name:'NATURAL', description:'ירוק מרווה, קרם וחוויה טבעית רגועה.', layout:'organic', colors:{background:'#f5f3e8',surface:'#fffdf5',ink:'#344238',accent:'#657d66',muted:'#737b70'} },
  ],
};

export function getBrandTemplates(businessType) {
  if (businessType === 'beauty') return BRAND_TEMPLATES.beauty;
  if (businessType === 'barber') return BRAND_TEMPLATES.barber;
  return [];
}

export function getBrandTemplate(businessType, templateId) {
  return getBrandTemplates(businessType).find(template => template.id === templateId)
    || getBrandTemplates(businessType)[0]
    || null;
}
