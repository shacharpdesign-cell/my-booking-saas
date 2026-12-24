export function getBrandTemplates(businessType) {
  if (businessType === 'beauty') return [
    {id:'luxury',name:'LUXURY',layout:'boutique',colors:{background:'#fbf7ef',surface:'#fffdf8',ink:'#442f38',accent:'#a57c45'}},
    {id:'soft',name:'SOFT',layout:'soft',colors:{background:'#fff6f7',surface:'#ffffff',ink:'#4b2e38',accent:'#a95f78'}},
    {id:'natural',name:'NATURAL',layout:'organic',colors:{background:'#f5f3e8',surface:'#fffdf5',ink:'#344238',accent:'#657d66'}},
  ];
  if (businessType === 'barber') return [
    {id:'terra',name:'TERRA',layout:'editorial',colors:{background:'#f7f1e8',surface:'#fffaf3',ink:'#3e2a22',accent:'#b85d3b'}},
    {id:'noir',name:'NOIR',layout:'monochrome',colors:{background:'#181816',surface:'#262624',ink:'#ffffff',accent:'#d5b887'}},
    {id:'lavender',name:'LAVENDER',layout:'rounded',colors:{background:'#f4eff8',surface:'#fffaff',ink:'#3f2846',accent:'#70445f'}},
  ];
  return [];
}
